#!/usr/bin/env bash
# dashboard.sh [--port N] [--fg] | stop | status -> the dashboard (Postgres + API + web app) on 127.0.0.1:N (default 8780). Also `cloz-panel`.
#   (default)  idempotent: if it already answers, only prints the URL; else starts it in the background (log + pid in $CLOZ_HOME) and waits until ready
#   --fg       run in the foreground (Ctrl+C stops it)         stop   stop the background one (Postgres stays up)
# Starts Postgres if it is down (dashboard/db.sh); first run builds dashboard/.venv and dashboard/frontend/dist.
set -euo pipefail
d=$(cd "$(dirname "$(readlink -f "$0")")/../dashboard" && pwd); S="${CLOZ_HOME:-$HOME/.local/state/cloz}"; mkdir -p "$S"
pidf=$S/dashboard.pid; log=$S/dashboard.log; port=8780; fg=0; cmd=start
while [ $# -gt 0 ]; do case $1 in
  --port) port=${2:?--port needs a number}; shift;; --fg) fg=1;; stop|status) cmd=$1;;
  -h|--help) sed -n '2,6p' "$0"; exit 0;; *) echo "usage: cloz-panel [--port N] [--fg] | stop | status" >&2; exit 2;; esac; shift; done
case $port in ''|*[!0-9]*) echo "cloz-panel: bad port '$port'" >&2; exit 1;; esac
url=http://127.0.0.1:$port
up() { curl -sf -m 2 "$url/overview" >/dev/null 2>&1; }
case $cmd in
  status) up && echo "running: $url" || { echo "not running"; exit 1; }; exit 0;;
  stop) pid=$(cat "$pidf" 2>/dev/null || true)
    [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null && { kill "$pid"; rm -f "$pidf"; echo "stopped"; } || echo "not running (no pid file)"; exit 0;;
esac
up && { echo "cloz-panel: $url (ya en marcha)"; exit 0; }
ss -ltn | awk '{print $4}' | grep -q ":$port\$" && { echo "cloz-panel: port $port busy by something else; use --port N" >&2; exit 1; }
DATABASE_URL=$("$d/db.sh"); export DATABASE_URL
[ -x "$d/.venv/bin/uvicorn" ] || { python3 -m venv "$d/.venv" && "$d/.venv/bin/pip" install -q -r "$d/backend/requirements.txt"; }
[ -d "$d/frontend/dist" ] || { (cd "$d/frontend" && npm install --silent && npm run build --silent) || echo "cloz-panel: frontend build failed (API only)" >&2; }
run=("$d/.venv/bin/uvicorn" app:app --app-dir "$d/backend" --host 127.0.0.1 --port "$port" --log-level warning)
if [ $fg = 1 ]; then echo "cloz-panel: $url (Ctrl+C para parar)"; exec "${run[@]}"; fi
nohup setsid "${run[@]}" >>"$log" 2>&1 & echo $! > "$pidf"
for _ in $(seq 40); do up && { echo "cloz-panel: $url"; exit 0; }; kill -0 "$(cat "$pidf")" 2>/dev/null || break; sleep 0.5; done
echo "cloz-panel: did not start; see $log" >&2; tail -5 "$log" >&2; exit 1
