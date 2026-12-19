import json, os, re, sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HOME = os.environ.get("CLOZ_HOME") or os.path.expanduser("~/.local/state/cloz")
PAGE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "web.html")


def ids(d, strip=""):
    return {f[: -len(strip)] if strip else f for f in os.listdir(d)} if os.path.isdir(d) else set()


def prog(p):
    try:
        with open(p) as f:
            lines = [re.sub(r"^\S+ [A-Z]+ ", "", l.strip()) for l in f if l.strip()]
    except FileNotFoundError:
        return None, None
    return (lines[0], lines[-1]) if lines else (None, None)


def agent(p, i):
    state = None
    rep = os.path.join(p, "inbox", i + ".md")
    if os.path.exists(rep):
        with open(rep) as f:
            m = re.search(r"^STATUS: *([A-Z]+)", f.read(), re.M)
        state = {"DONE": "listo-para-revisar", "FAIL": "bloqueado", "BLOCKED": "bloqueado"}.get(m and m.group(1), "trabajando")
    elif os.path.exists(os.path.join(p, "panes", i)):
        state = "trabajando"
    else:
        state = "muerto"
    intent, last = prog(os.path.join(p, "log", i + ".log"))
    return {"id": i, "state": state, "intent": intent, "last": last}


def project(p):
    every = ids(p + "/inbox", ".md") | ids(p + "/panes") | ids(p + "/agents")
    return {"agents": [agent(p, i) for i in sorted(every)]}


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
