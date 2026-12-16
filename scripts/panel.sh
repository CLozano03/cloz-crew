#!/usr/bin/env bash
# panel.sh [--port N] | --json [FEATURE] -> read-only local status panel (view over existing state; never writes).
#   --json [FEATURE]  one JSON: {status,decisions,budget,quota,queue,log}. A failing source gives {"error": "..."} under its key.
#   --port N          serve on 127.0.0.1:N (default 8765): GET /state.json (= --json), GET / (scripts/lib/panel.html). GET only.
#   Phone: CLOZ_PANEL_BIND=<tailscale ip> CLOZ_PANEL_TOKEN=<secret> -> also POST /answer/<id> (header X-Token, body = answer text) = decide.sh answer.
#          Without a token POST stays disabled (501) and bind is forced to 127.0.0.1.
# Sources: status.sh --json, decide.sh list --no-sweep, budget.sh, quota.sh status, usage-now.sh, $CLOZ_HOME/queue/*.json,
#          last 20 lines of $CLOZ_HOME/decisions/log.jsonl.
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
case ${1:-} in -h|--help) sed -n '2,7p' "$0"; exit 0;; esac
export PANEL_HERE=$here
exec python3 - "$@" <<'PY'
import hmac, json, os, re, subprocess, sys
from http.server import BaseHTTPRequestHandler, HTTPServer
here = os.environ["PANEL_HERE"]
home = os.environ.get("CLOZ_HOME") or os.path.expanduser("~/.local/state/cloz")

def run(*cmd):
    p = subprocess.run([os.path.join(here, cmd[0])] + list(cmd[1:]), capture_output=True, text=True, timeout=30)
    if p.returncode:
        raise RuntimeError((p.stderr or p.stdout).strip()[:300] or "exit %d" % p.returncode)
    out = p.stdout.strip()
    try: return json.loads(out)
    except ValueError: return out

def queue():
    d = os.path.join(home, "queue")
    return [json.load(open(os.path.join(d, f))) for f in sorted(os.listdir(d)) if f.endswith(".json")] if os.path.isdir(d) else []

def log():
    f = os.path.join(home, "decisions", "log.jsonl")
    return open(f).read().splitlines()[-20:] if os.path.exists(f) else []

def src(fn, *a):
    try: return fn(*a)
    except Exception as e: return {"error": str(e) or type(e).__name__}

def state(feature):
    st = ["status.sh"] + ([feature] if feature else []) + ["--json"]
    return {"status": src(run, *st), "decisions": src(run, "decide.sh", "list", "--no-sweep"),
            "budget": src(run, "budget.sh"),
            "quota": {"spawns": src(run, "quota.sh", "status"), "usage_now": src(run, "usage-now.sh")},
            "queue": src(queue), "log": src(log)}

a = sys.argv[1:]
if a[:1] == ["--json"]:
    print(json.dumps(state(a[1] if len(a) > 1 else None))); sys.exit(0)
port = 8765
if a[:1] == ["--port"] and len(a) > 1: port = int(a[1]) if a[1].isdigit() else sys.exit("cloz-panel: puerto invalido %r; usa --port N (numero)" % a[1])
elif a: sys.exit("usage: panel.sh [--port N] | --json [FEATURE]")

class H(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/state.json":
            body = subprocess.run([os.path.join(here, "panel.sh"), "--json"], capture_output=True).stdout; ct = "application/json"
        elif self.path == "/":
            p = os.path.join(here, "lib", "panel.html")
            body = open(p, "rb").read() if os.path.exists(p) else b"<h1>cloz-panel</h1>"; ct = "text/html; charset=utf-8"
        else:
            self.send_error(404); return
        self.send_response(200); self.send_header("Content-Type", ct); self.send_header("Content-Length", str(len(body))); self.end_headers()
        self.wfile.write(body)
    def do_POST(self):
        tok = os.environ.get("CLOZ_PANEL_TOKEN", ""); m = re.fullmatch(r"/answer/([\w.-]+)", self.path)
        if not tok: self.send_error(501); return
        if not hmac.compare_digest(self.headers.get("X-Token", ""), tok): self.send_error(403); return
        if not m: self.send_error(404); return
        text = self.rfile.read(min(int(self.headers.get("Content-Length") or 0), 4096)).decode("utf-8", "replace").strip()
        if not text: self.send_error(400); return
        try: run("decide.sh", "answer", m.group(1), text); code = 200
        except Exception: code = 404
        self.send_response(code); self.send_header("Content-Length", "0"); self.end_headers()
    def log_message(self, *a): pass

bind = os.environ.get("CLOZ_PANEL_BIND", "127.0.0.1") if os.environ.get("CLOZ_PANEL_TOKEN") else "127.0.0.1"
try: srv = HTTPServer((bind, port), H)
except OSError as e: sys.exit("cloz-panel: no se pudo abrir el puerto %d (%s); prueba --port N" % (port, e.strerror))
print("cloz-panel: http://%s:%d (Ctrl+C para parar)" % (bind, port), flush=True)
try: srv.serve_forever()
except KeyboardInterrupt: pass
PY
