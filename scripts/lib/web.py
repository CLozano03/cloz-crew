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


def project(p):
    out = []
    for i, st in states(p):  # the six states come from scripts/lib/agent-state.sh, same as status.sh
        intent, last = prog(os.path.join(p, "log", i + ".log"))
        out.append({"id": i, "state": st or None, "intent": intent, "last": last})
    return {"agents": out}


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


port = int(os.environ.get("CLOZ_WEB_PORT", "8787"))
print(f"cloz-web on http://127.0.0.1:{port}", file=sys.stderr)
ThreadingHTTPServer(("127.0.0.1", port), H).serve_forever()
