"""Dashboard API. Read-only over Postgres; the only writer is the ingestor thread. GET /workers /tasks /events /overview /stream (SSE)."""
import asyncio, glob, json, os, re, subprocess, threading, time
import psycopg
from psycopg.rows import dict_row
from fastapi import FastAPI, HTTPException, Query
from fastapi.responses import StreamingResponse
from fastapi.staticfiles import StaticFiles
import ingest

DSN = os.environ["DATABASE_URL"]
EVENTS = os.environ.get("CLOZ_EVENTS") or os.path.join(os.environ.get("CLOZ_HOME") or os.path.expanduser("~/.local/state/cloz"), "events.jsonl")
app = FastAPI(title="cloz dashboard")


def q(sql, args=()):
    with psycopg.connect(DSN, row_factory=dict_row) as c:
        return c.execute(sql, args).fetchall()


def _loop():
    conn = None
    while True:
        try:
            conn = conn or psycopg.connect(DSN, autocommit=True)
            ingest.ingest(conn, EVENTS)
        except Exception as e:   # DB restarting etc.: retry, the offset makes it lossless
            print("ingest:", e, flush=True); conn = None
        time.sleep(1)


@app.on_event("startup")
def start():
    with psycopg.connect(DSN, autocommit=True) as c:
        ingest.init(c)
        print("backfill:", ingest.backfill(c, os.path.dirname(EVENTS)), "events", flush=True)
    threading.Thread(target=_loop, daemon=True).start()


@app.get("/workers")
def workers(status: str | None = None, project: str | None = None, limit: int = Query(200, le=1000)):
    return q("""select * from workers where (%s::text is null or status=%s) and (%s::text is null or project=%s)
                order by coalesce(last_event_at, started_at) desc nulls last limit %s""", (status, status, project, project, limit))


@app.get("/workers/{project:path}/{wid}/{run}")
def worker(project: str, wid: str, run: int):
    w = q("select * from workers where project=%s and id=%s and run=%s", (project, wid, run))
    if not w: raise HTTPException(404)
    return {**w[0], "events": q("select ts,type,data from events where project=%s and worker_id=%s order by id", (project, wid))}


_bl = {"at": 0, "v": []}
_age = {}
_subj = {}


def _subjects(project):
    """Commit subjects of every ref, cached 5 min per project."""
    at, v = _subj.get(project, (0, None))
    if time.time() - at > 300:
        r = subprocess.run(["git", "-C", project, "log", "--all", "-n", "20000", "--format=%s"], capture_output=True, text=True)
        v = r.stdout.splitlines(); _subj[project] = (time.time(), v)
    return v


_merged = {}


def _merged_branches(project):
    """Branches already contained in develop/main/master (the first that exists), cached 5 min."""
    at, v = _merged.get(project, (0, None))
    if time.time() - at > 300:
        v = set()
        for base in ("develop", "main", "master"):
            r = subprocess.run(["git", "-C", project, "branch", "--merged", base, "--format=%(refname:short)"], capture_output=True, text=True)
            if r.returncode == 0: v = {b for b in r.stdout.split() if b != base}; break
        _merged[project] = (time.time(), v)
    return v


def _done_in_git(project, feature, stem):
    """Evidence that work shipped without a task: a merge of the feature into develop/main/master, or a commit naming <feature>/<stem|NN>."""
    num = re.escape(stem.split("-")[0]); f = re.escape(feature)
    ship = re.compile(rf"^Merge .*{f}.* into ['\"]?(develop|main|master)\b")
    one = re.compile(rf"\b{f}[/-]({re.escape(stem)}|{num})\b")
    if any(b.rsplit("/", 1)[-1] == feature or b.endswith(f"/{feature}/{stem}") for b in _merged_branches(project)): return True
    return any(ship.search(m) or one.search(m) for m in _subjects(project))


def _ticket_time(project, f):
    """Last commit time of the ticket file (checkout rewrites mtimes); mtime if untracked. Cached per (file, mtime)."""
    mt = os.path.getmtime(f)
    if (f, mt) not in _age:
        r = subprocess.run(["git", "-C", project, "log", "-1", "--format=%ct", "--", f], capture_output=True, text=True)
        _age[(f, mt)] = int(r.stdout.strip()) if r.stdout.strip() else mt
    return _age[(f, mt)]


@app.get("/backlog")
def backlog():
    """Tickets from every known project's .scratch/*/issues/*.md. A ticket's state is its task's status when a task with the
    same id (see below) exists, else 'pending' (never launched, ticket < 7 days old) or 'old' (older: probably done by other means). Cached 30 s: it scans the disk, not the DB."""
    if time.time() - _bl["at"] < 30: return _bl["v"]
    tasks = {(t["project"], t["id"]): t["status"] for t in q("select project,id,status from tasks")}
    out = []
    for project in sorted({p for p, _ in tasks}):
        for f in sorted(glob.glob(os.path.join(project, ".scratch", "*", "issues", "*.md"))):
            try: text = open(f, errors="replace").read(4000)
            except OSError: continue
            stem = os.path.basename(f)[:-3]; feature = f.split("/")[-3]
            title = (re.search(r"^#\s*(.+)$", text, re.M) or [None, stem])[1]
            st = (re.search(r"^\*\*Status:\*\*\s*(\S+)", text, re.M) or [None, ""])[1]
            blocked = (re.search(r"^\*\*Blocked by:\*\*\s*(.+)$", text, re.M) or [None, "none"])[1].strip()
            num = stem.split("-")[0]   # workers were launched as <stem>, <feature>-<NN> or <feature>-<stem>
            state = next((tasks[(project, c)] for c in (stem, f"{feature}-{num}", f"{feature}-{stem}") if (project, c) in tasks), None)
            if state is None and _done_in_git(project, feature, stem): state = "done-git"
            if state is None: state = "closed" if st in ("done", "closed") else "pending" if time.time() - _ticket_time(project, f) < 7 * 86400 else "old"
            out.append({"project": project, "feature": feature, "id": stem, "title": title, "state": state, "blocked_by": None if blocked.lower().startswith("none") else blocked})
    _bl.update(at=time.time(), v=out)
    return out


@app.get("/tasks")
def tasks(status: str | None = None, project: str | None = None):
    return q("""select t.*, coalesce((select json_agg(json_build_object('id',w.id,'run',w.run,'status',w.status) order by w.started_at)
                from workers w where w.project=t.project and w.task_id=t.id),'[]') as workers
                from tasks t where (%s::text is null or status=%s) and (%s::text is null or project=%s) order by updated_at desc""",
             (status, status, project, project))


@app.get("/events")
def events(project: str | None = None, worker: str | None = None, type: str | None = None, after: int = 0, limit: int = Query(100, le=1000)):
    return q("""select id,ts,type,project,worker_id,task_id,data from events where id>%s and (%s::text is null or project=%s)
                and (%s::text is null or worker_id=%s) and (%s::text is null or type like %s) order by id desc limit %s""",
             (after, project, project, worker, worker, type, (type or "") + "%", limit))


@app.get("/overview")
def overview():
    by = lambda t: {r["status"]: r["n"] for r in q(f"select status, count(*) n from {t} group by 1")}
    attention = q("""select project,id,run,status,reason,last_line,last_event_at from workers where status in ('failed','needs_review')
                     and ended_at > now() - interval '3 days' order by ended_at desc limit 50""")
    stale = q("""select project,id,run,last_line,last_event_at from workers where status='running' and last_event_at < now() - interval '30 minutes'""")
    return {"workers": by("workers"), "tasks": by("tasks"), "attention": attention, "stale": stale,
            "decisions_open": q("select * from decisions order by opened_at desc limit 20"),
            "projects": q("select project, count(*) n from tasks group by 1 order by 2 desc")}


@app.get("/stream")
async def stream(after: int | None = None):
    async def gen():
        last = after if after is not None else (q("select coalesce(max(id),0) m from events")[0]["m"])
        while True:
            for r in reversed(await asyncio.to_thread(events, None, None, None, last, 200)):
                last = r["id"]; yield f"id: {last}\ndata: {json.dumps(r, default=str)}\n\n"
            yield ": keepalive\n\n"; await asyncio.sleep(1)
    return StreamingResponse(gen(), media_type="text/event-stream")


DIST = os.path.join(os.path.dirname(__file__), "..", "frontend", "dist")
if os.path.isdir(DIST):   # after every API route, so it only catches what they do not
    app.mount("/", StaticFiles(directory=DIST, html=True))
