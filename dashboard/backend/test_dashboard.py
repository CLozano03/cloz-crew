"""Ingestor + API tests against a throwaway schema in the dashboard DB. Run: tests/dashboard.test.sh"""
import json, os, subprocess, sys, tempfile, uuid
import psycopg
sys.path.insert(0, os.path.dirname(__file__))
import ingest

base = os.environ["DATABASE_URL"]; schema = "t_" + uuid.uuid4().hex[:8]
admin = psycopg.connect(base, autocommit=True); admin.execute(f"create schema {schema}")
os.environ["DATABASE_URL"] = base + ("&" if "?" in base else "?") + f"options=-csearch_path%3D{schema}"
tmp = tempfile.mkdtemp(); ev = os.path.join(tmp, "events.jsonl"); os.environ["CLOZ_EVENTS"] = ev
EMIT = os.path.join(os.path.dirname(__file__), "../../scripts/emit.sh")
def emit(*a): subprocess.run([EMIT, *a], check=True, env={**os.environ, "CLOZ_EVENTS": ev})
P = "project=/p/app"
rep = os.path.join(tmp, "r.md"); open(rep, "w").write("STATUS: FAIL\nboom\n")
try:
    conn = psycopg.connect(os.environ["DATABASE_URL"], autocommit=True); ingest.init(conn)
    emit("worker.queued", P, "id=01-a", "profile=implement", "skill=tdd", "reason=budget")
    emit("worker.started", P, "id=01-a", "profile=implement", "skill=tdd", "model=claude-sonnet-5-6", "feature=f", "ticket=/x/01-a.md", "branch=cloz/f/01-a")
    emit("worker.progress", P, "id=01-a", "state=SIGO", "line=half way")
    assert ingest.ingest(conn, ev) == 3
    w = conn.execute("select status, model, last_line, run, task_id from workers").fetchall()
    assert w == [("running", "claude-sonnet-5-6", "SIGO half way", 1, "01-a")], w   # queued + started = ONE run
    assert ingest.ingest(conn, ev) == 0                                              # offset: nothing applied twice

    emit("worker.failed", P, "id=01-a", "status=FAIL", f"report={rep}")
    emit("worker.started", P, "id=01-a", "profile=implement")                        # respawn of the same id
    assert conn.execute("select count(*) from events").fetchone()[0] == 3
    ingest.ingest(conn, ev)
    r = conn.execute("select run, status, report from workers order by run").fetchall()
    assert r == [(1, "failed", "STATUS: FAIL\nboom\n"), (2, "running", None)], r
    assert conn.execute("select status, feature, title from tasks").fetchone() == ("in_progress", "f", "01-a.md")

    emit("worker.completed", P, "id=01-a"); ingest.ingest(conn, ev)
    assert conn.execute("select status from tasks").fetchone()[0] == "review"
    emit("worker.started", P, "id=01-a-review"); emit("worker.completed", P, "id=01-a-review"); ingest.ingest(conn, ev)
    assert conn.execute("select status from tasks").fetchone()[0] == "done"
    assert conn.execute("select count(*) from tasks").fetchone()[0] == 1             # the review is not a task of its own

    emit("worker.dead", P, "id=02-b"); emit("worker.blocked", P, "id=03-c", "reason=policy")
    emit("decision.opened", P, "id=d1", "worker=03-c", "title=T", "urgency=now", "kind=decision")
    ingest.ingest(conn, ev)
    assert dict(conn.execute("select id, status from workers where id in ('02-b','03-c')").fetchall()) == {"02-b": "failed", "03-c": "needs_review"}
    assert conn.execute("select title from decisions").fetchone()[0] == "T"

    with open(ev, "a") as f: f.write("not json\n{\"type\":\"worker.progress\",\"project\":\"/p/app\",\"ts\":1,\"id\":\"01-")  # corrupt + half-written
    assert ingest.ingest(conn, ev) == 0                                              # corrupt skipped, partial line waits
    with open(ev, "a") as f: f.write("a\"}\n")
    assert ingest.ingest(conn, ev) == 1
    open(ev, "w").close(); emit("worker.queued", P, "id=09-z"); assert ingest.ingest(conn, ev) == 1   # truncated file: restart at 0

    # backfill: legacy state dir (meta/inbox/wt/log/roots + usage.jsonl), run once, skips ids already known
    h = os.path.join(tmp, "home"); sd = os.path.join(h, "app-123")
    for sub in ("meta", "inbox", "wt", "log", "roots", "panes"): os.makedirs(os.path.join(sd, sub))
    for i, st in (("10-ok", "DONE"), ("11-bad", "FAIL"), ("12-live", None), ("13-gone", None)):
        open(os.path.join(sd, "meta", i + ".json"), "w").write(json.dumps({"id": i, "profile": "implement", "skill": "tdd", "kind": "pi", "started": 1700000000}))
        open(os.path.join(sd, "roots", i), "w").write("/p/legacy")
        if st: open(os.path.join(sd, "inbox", i + ".md"), "w").write(f"STATUS: {st}\nEVIDENCE: x\n")
    open(os.path.join(sd, "panes", "12-live"), "w").write("p1")
    open(os.path.join(sd, "wt", "10-ok.env"), "w").write("feature=ft\nbranch=cloz/ft/10-ok\npath=/w/10\nbase=abc\n")
    open(os.path.join(sd, "log", "10-ok.log"), "w").write("10:00 SIGO tests\n10:05 TERMINADA ok\n")
    open(os.path.join(h, "usage.jsonl"), "w").write(json.dumps({"id": "10-ok", "started": 1700000000, "ended": 1700000600, "tokens": {"model": "claude-sonnet-5-6"}}) + "\n")
    emit("worker.started", "project=/p/legacy", "id=11-bad")   # already known from the live log: backfill must not touch it
    ingest.ingest(conn, ev)
    assert ingest.backfill(conn, h) == 6 and ingest.backfill(conn, h) == 0
    r = {x[0]: x[1:] for x in conn.execute("select id,status,model,branch,last_line from workers where project='/p/legacy'").fetchall()}
    assert r["10-ok"] == ("completed", "claude-sonnet-5-6", "cloz/ft/10-ok", "10:05 TERMINADA ok"), r
    assert conn.execute("select status from tasks where id='10-ok'").fetchone()[0] == "done"
    assert r["11-bad"][0] == "running" and r["12-live"][0] == "running" and r["13-gone"][0] == "failed", r

    from fastapi.testclient import TestClient
    import app as appmod
    c = TestClient(appmod.app)   # no `with`: startup (ingest thread) not needed, data is already in
    assert {x["id"] for x in c.get("/workers").json()} >= {"01-a", "02-b", "09-z"}
    assert c.get("/workers", params={"status": "needs_review"}).json()[0]["id"] == "03-c"
    assert c.get("/tasks").json()[0]["workers"]
    ov = c.get("/overview").json(); assert ov["workers"]["failed"] >= 2 and {a["id"] for a in ov["attention"]} >= {"02-b", "03-c"}
    d = c.get("/workers//p/app/01-a/1").json(); assert d["report"].startswith("STATUS: FAIL") and any(e["type"] == "worker.started" for e in d["events"])
    assert c.get("/workers//p/app/nope/1").status_code == 404
    assert c.get("/events", params={"type": "worker.f"}).json()[0]["type"] == "worker.failed"
    print("ok   dashboard ingest + api")
finally:
    admin.execute(f"drop schema {schema} cascade")
