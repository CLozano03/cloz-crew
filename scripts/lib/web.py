import json, os, re, subprocess, sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HOME = os.environ.get("CLOZ_HOME") or os.path.expanduser("~/.local/state/cloz")
HERE = os.path.dirname(os.path.abspath(__file__))
PAGE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "web.html")


def prog(p):
    try:
        with open(p) as f:
            lines = [re.sub(r"^\S+ [A-Z]+ ", "", l.strip()) for l in f if l.strip()]
    except FileNotFoundError:
        return None, None
    return (lines[0], lines[-1]) if lines else (None, None)


def states(p):
    r = subprocess.run([os.path.join(HERE, "..", "agent-state.sh"), p], capture_output=True, text=True)
    if r.returncode:
        raise RuntimeError(r.stderr.strip() or "agent-state.sh failed")
    return [l.split("\t") for l in r.stdout.splitlines()]


def kv(f):
    d = {}
    try:
        for l in open(f):
            if l.rstrip("\n") == "---":
                break
            if l.startswith(" "):  # continuation of a multi-line value
                continue
            k, _, v = l.partition(":")
            d[k.strip()] = v.strip()
    except OSError:
        pass
    return d


def pending(p, name):
    """Inbox (open decisions + pending msgs to human) and wait edges, from decisions/*.md and messages.jsonl."""
    inbox, waits, refs = [], [], set()
    repo = re.sub(r"-[0-9]*$", "", name)  # decide.sh writes the repo name; state dir is <repo>-<cksum>
    dd = os.path.join(HOME, "decisions")
    for f in sorted(os.listdir(dd)) if os.path.isdir(dd) else []:
        d = kv(os.path.join(dd, f)) if f.endswith(".md") else {}
        if d.get("status") == "open" and d.get("project", "none") in (repo, "none", ""):
            refs.add(f[:-3])
            inbox.append({"kind": "decision", "id": f[:-3], "from": d.get("from"), "title": d.get("title"), "urgency": d.get("urgency")})
    try:
        with open(os.path.join(p, "messages.jsonl")) as f:
            msgs = [json.loads(l) for l in f if l.strip()]
    except FileNotFoundError:
        msgs = []
    for m in msgs:
        if m.get("status") != "pending" or m.get("kind") == "answer":
            continue
        waits.append({"from": m.get("from"), "to": m.get("to")})
        if m.get("to") == "human" and m.get("ref") not in refs:
            inbox.append({"kind": "message", "from": m.get("from"), "title": m.get("reason")})
    return inbox, waits


def project(p):
    out = []
    for i, st in states(p):  # the six states come from scripts/lib/agent-state.sh, same as status.sh
        intent, last = prog(os.path.join(p, "log", i + ".log"))
        out.append({"id": i, "state": st or None, "intent": intent, "last": last})
    inbox, waits = pending(p, os.path.basename(p))
    # graph: live agents (working or waiting) plus anyone on a pending edge; idle/dead/reviewed ones are left out
    nodes = {a["id"] for a in out if a["state"] in ("trabajando", "esperando-humano", "esperando-agente")}
    nodes |= {x for w in waits for x in (w["from"], w["to"])}
    return {"agents": out, "inbox": inbox, "waits": waits, "nodes": sorted(n for n in nodes if n)}


def state():
    out = {}
    for n in sorted(os.listdir(HOME)) if os.path.isdir(HOME) else []:
        p = os.path.join(HOME, n)
        if not os.path.isdir(p + "/inbox"):
            continue
        try:
            out[n] = project(p)
        except Exception as e:
            out[n] = {"error": str(e)}
    return {"projects": out}


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/state.json":
            body, ct = json.dumps(state()).encode(), "application/json"
        elif self.path == "/":
            body, ct = open(PAGE, "rb").read(), "text/html; charset=utf-8"
        else:
            return self.send_error(404)
        self.send_response(200)
        self.send_header("Content-Type", ct)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


host = os.environ.get("CLOZ_WEB_HOST", "127.0.0.1")  # another host only behind a loopback publish (docs/DOCKER.md): there is no auth
port = int(os.environ.get("CLOZ_WEB_PORT", "8787"))
print(f"cloz-web on http://{host}:{port}", file=sys.stderr)
ThreadingHTTPServer((host, port), H).serve_forever()
