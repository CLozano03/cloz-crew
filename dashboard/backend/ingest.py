"""Tails events.jsonl into Postgres and derives workers/tasks. Pure function of (events file, offset): safe to restart at any time.
Offset and rows are written in ONE transaction, so a crash never double-applies or skips an event."""
import json, os
from datetime import datetime, timezone

SCHEMA = os.path.join(os.path.dirname(__file__), "schema.sql")
# worker status per event type; blocked = a human has to look at it (policy gate or BLOCKED report)
STATUS = {"worker.queued": "queued", "worker.started": "running", "worker.completed": "completed",
          "worker.failed": "failed", "worker.blocked": "needs_review", "worker.dead": "failed"}
OPEN = ("queued", "running")


def init(conn):
    conn.execute(open(SCHEMA).read())  # conn must be autocommit (ingest() relies on real transactions)


def task_of(wid):  # the auto-review worker "<id>-review" belongs to task <id>
    return wid[:-7] if wid.endswith("-review") else wid


def _ts(sec):
    return datetime.fromtimestamp(sec, timezone.utc)


def _read_report(path):
    try:
        return open(path, errors="replace").read()[:20000]
    except (OSError, TypeError):
        return None


def _task_status(cur, project, tid):
    # the task follows its latest non-review worker; DONE only once the review worker also completed
    rows = cur.execute("select id, status from workers where project=%s and task_id=%s order by started_at nulls last, run, id",
                       (project, tid)).fetchall()
    main = [s for i, s in rows if not i.endswith("-review")]
    if not main: return "todo"
    s = main[-1]
    if s in OPEN: return "in_progress" if s == "running" else "todo"
    if s == "completed":
        rev = [x for i, x in rows if i.endswith("-review")]
        return "done" if rev and rev[-1] == "completed" else "review"
    return "blocked"


def apply(cur, ev):
    t, project, d = ev["type"], ev["project"], ev
    wid = d.get("id") if t.startswith(("worker.", "git.")) else d.get("worker")
    task = task_of(wid) if wid else None
    ts = _ts(ev["ts"])
    cur.execute("insert into events (ts,type,project,worker_id,task_id,data) values (%s,%s,%s,%s,%s,%s)",
                (ts, t, project, wid, task, json.dumps(ev)))
    if t in STATUS and wid:
        st = STATUS[t]
        row = cur.execute("select max(run) from workers where project=%s and id=%s", (project, wid)).fetchone()
        run = row[0]
        cur_status = cur.execute("select status from workers where project=%s and id=%s and run=%s", (project, wid, run)).fetchone() if run else None
        if run is None or cur_status[0] not in OPEN:   # respawn of a finished id = new run
            run = (run or 0) + 1
            cur.execute("insert into workers (project,id,run,task_id,status) values (%s,%s,%s,%s,%s)", (project, wid, run, task, st))
        sets = {"status": st, "last_event": t, "last_event_at": ts}
        if t == "worker.started":
            sets.update(started_at=ts, ended_at=None, **{k: d.get(k) or None for k in
                        ("agent", "profile", "skill", "model", "kind", "feature", "ticket", "branch", "worktree")})
        if t == "worker.queued":
            sets.update(profile=d.get("profile"), skill=d.get("skill"), reason=d.get("reason"))
        if st not in OPEN:
            sets.update(ended_at=ts, reason=d.get("reason") or ("agent gone, no report" if t == "worker.dead" else None))
            if d.get("report"): sets["report"] = _read_report(d["report"])
        cols = ", ".join(f"{k}=%s" for k in sets)
        cur.execute(f"update workers set {cols} where project=%s and id=%s and run=%s", [*sets.values(), project, wid, run])
        title = os.path.basename(d.get("ticket") or "") or None
        cur.execute("""insert into tasks (project,id,feature,status,title,created_at,updated_at) values (%s,%s,%s,'todo',%s,%s,%s)
                       on conflict (project,id) do update set feature=coalesce(tasks.feature,excluded.feature),
                       title=coalesce(tasks.title,excluded.title), updated_at=excluded.updated_at""",
                    (project, task, d.get("feature") or None, title, ts, ts))
        cur.execute("update tasks set status=%s where project=%s and id=%s", (_task_status(cur, project, task), project, task))
    elif t == "worker.progress" and wid:
        cur.execute("""update workers set last_event=%s, last_event_at=%s, last_line=%s where project=%s and id=%s
                       and run=(select max(run) from workers where project=%s and id=%s)""",
                    (t, ts, f'{d.get("state","")} {d.get("line","")}'.strip(), project, wid, project, wid))
    elif t == "decision.opened":
        cur.execute("insert into decisions (project,id,worker_id,title,urgency,kind,opened_at) values (%s,%s,%s,%s,%s,%s,%s) on conflict do nothing",
                    (project, d["id"], wid, d.get("title"), d.get("urgency"), d.get("kind"), ts))


def ingest(conn, path):
    """Apply every complete new line of `path`. Returns the number of events applied."""
    try: size = os.path.getsize(path)
    except OSError: return 0
    row = conn.execute("select byte_offset from ingest_state where src=%s", (path,)).fetchone()
    off = row[0] if row else 0
    if size < off: off = 0   # file was truncated or replaced: start over (events table keeps history)
    with open(path, "rb") as f:
        f.seek(off); chunk = f.read()
    end = chunk.rfind(b"\n") + 1   # a half-written last line waits for the next round
    n = 0
    with conn.transaction(), conn.cursor() as cur:
        for line in chunk[:end].splitlines():
            try: ev = json.loads(line); ev["type"], ev["project"], ev["ts"]
            except (ValueError, KeyError): continue   # corrupt line: skip, never wedge the ingestor
            apply(cur, ev); n += 1
        cur.execute("insert into ingest_state (src,byte_offset) values (%s,%s) on conflict (src) do update set byte_offset=excluded.byte_offset",
                    (path, off + end))
    return n


def backfill(conn, home):
    """One-off: rebuild workers from the state dirs written before events existed (meta/, inbox/, wt/, log/, roots/ + usage.jsonl).
    Synthesises the same events emit.sh would have written (ts from file times) and feeds them to apply(). Skips ids already known."""
    if conn.execute("select 1 from ingest_state where src='backfill'").fetchone(): return 0
    usage = {}
    try:
        for line in open(os.path.join(home, "usage.jsonl")):
            try: u = json.loads(line); usage[(u["id"], u.get("started"))] = u
            except (ValueError, KeyError): pass
    except OSError: pass
    evs = []
    for d in sorted(p for p in (os.path.join(home, n) for n in os.listdir(home)) if os.path.isdir(os.path.join(p, "meta"))):
        roots = [open(os.path.join(d, "roots", r)).read().strip() for r in os.listdir(os.path.join(d, "roots"))] if os.path.isdir(os.path.join(d, "roots")) else []
        for m in os.listdir(os.path.join(d, "meta")):
            try: meta = json.load(open(os.path.join(d, "meta", m)))
            except (OSError, ValueError): continue
            wid = meta["id"]; env = {}
            try:
                for l in open(os.path.join(d, "wt", wid + ".env")):
                    k, _, v = l.strip().partition("="); env[k] = v.strip("'\"")
            except OSError: pass
            rf = os.path.join(d, "roots", wid)
            project = open(rf).read().strip() if os.path.exists(rf) else (roots[0] if roots else "?/" + os.path.basename(d).rsplit("-", 1)[0])
            if "-wt/" in project: continue   # a worktree path recorded as root: not a project of its own
            u = usage.get((wid, meta.get("started")), {})
            base = {"project": project, "id": wid}
            evs.append({**base, "type": "worker.started", "ts": meta["started"], "profile": meta.get("profile"), "skill": meta.get("skill"), "kind": meta.get("kind"),
                        "model": (u.get("tokens") or {}).get("model"), "branch": env.get("branch"), "worktree": env.get("path"), "feature": env.get("feature")})
            lf = os.path.join(d, "log", wid + ".log")
            if os.path.exists(lf):
                last = open(lf).read().strip().splitlines()[-1:] 
                if last: evs.append({**base, "type": "worker.progress", "ts": int(os.path.getmtime(lf)), "state": "", "line": last[0]})
            rep = os.path.join(d, "inbox", wid + ".md")
            if os.path.exists(rep):
                m_ = None
                for l in open(rep, errors="replace"):
                    if l.startswith("STATUS:"): m_ = l.split(":", 1)[1].split()[0] if l.split(":", 1)[1].split() else None; break
                typ = {"DONE": "worker.completed", "FAIL": "worker.failed"}.get(m_, "worker.blocked")
                evs.append({**base, "type": typ, "ts": int(u.get("ended") or os.path.getmtime(rep)), "status": m_ or "", "report": rep})
            elif not os.path.exists(os.path.join(d, "panes", wid)):
                evs.append({**base, "type": "worker.dead", "ts": int(u.get("ended") or meta["started"]), "reason": "no report (backfill)"})
    evs.sort(key=lambda e: e["ts"])
    n = 0
    with conn.transaction(), conn.cursor() as cur:
        known = {(p, i) for p, i in cur.execute("select project, id from workers").fetchall()}
        done = set()
        for e in evs:
            k = (e["project"], e["id"])
            if k in known: continue
            apply(cur, {kk: v for kk, v in e.items() if v is not None}); n += 1; done.add(k)
        # no auto-review existed back then: a legacy DONE is done, not "waiting for review"
        for p, i in done: cur.execute("update tasks set status='done' where project=%s and id=%s and status='review'", (p, task_of(i)))
        # old failures/dead test workers are history, not "needs you": the board ignores 'archived'
        cur.execute("update tasks set status='archived' where status in ('blocked','todo') and updated_at < now() - interval '1 day'")
        cur.execute("insert into ingest_state (src,byte_offset) values ('backfill',%s)", (n,))
    return n
