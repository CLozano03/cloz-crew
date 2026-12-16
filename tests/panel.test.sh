#!/usr/bin/env bash
# Tests for cloz-panel (scripts/panel.sh). Isolated CLOZ_HOME. Run: tests/panel.test.sh
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'kill $pid 2>/dev/null; rm -rf "$T"' EXIT; pid=
export CLOZ_HOME=$T/home; mkdir -p "$CLOZ_HOME/queue" "$CLOZ_HOME/decisions"; unset HERDR_ENV; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cd "$T" && git init -q repo && cd repo && mkdir -p .scratch/f/issues
printf '# 01: t\n\n**Blocked by:** None\n\n**Status:** ready-for-agent\n' > .scratch/f/issues/01-x.md
for i in $(seq 25); do echo "{\"n\":$i}"; done > "$CLOZ_HOME/decisions/log.jsonl"

out=$("$S/panel.sh" --json f)
ok "valid JSON with 6 keys"   'echo "$out" | jq -e "keys==[\"budget\",\"decisions\",\"log\",\"queue\",\"quota\",\"status\"]" >/dev/null'
ok "log = last 20 lines"      'echo "$out" | jq -e ".log|length==20 and .[19]==\"{\\\"n\\\":25}\"" >/dev/null'
ok "status carries tickets"   'echo "$out" | jq -e ".status.total==1" >/dev/null'

echo '{bad' > "$CLOZ_HOME/queue/x.json"
out=$("$S/panel.sh" --json f)
ok "broken source -> error, JSON intact" 'echo "$out" | jq -e ".queue.error and (.log|length)==20" >/dev/null'

port=$((20000 + RANDOM % 20000)); port2=$((port+1))
"$S/panel.sh" --port $port >/dev/null 2>&1 & pid=$!
for _ in $(seq 30); do curl -sf "http://127.0.0.1:$port/" >/dev/null && break; sleep 0.2; done
ok "/state.json served"       'curl -sf "http://127.0.0.1:$port/state.json" | jq -e "has(\"status\")" >/dev/null'
ok "/ served"                 'curl -sf "http://127.0.0.1:$port/" | grep -q state.json'
ok "GET only (POST -> 501)"   '[ "$(curl -s -o /dev/null -w %{http_code} -X POST "http://127.0.0.1:$port/")" = 501 ]'
ok "listens on 127.0.0.1 only" '[ "$(ss -ltn | awk "{print \$4}" | grep ":$port\$")" = "127.0.0.1:$port" ]'
timeout 2 "$S/panel.sh" --port $port2 >"$T/banner" 2>&1
err=$("$S/panel.sh" --port $port 2>&1); rc=$?
ok "busy port -> 1 line, --port hint, exit 1" '[ $rc = 1 ] && [ "$(echo "$err" | wc -l)" = 1 ] && echo "$err" | grep -q -- "--port"'
ok "start banner" 'grep -q "cloz-panel: http://127.0.0.1:$port2 (Ctrl+C para parar)" "$T/banner"'
err=$("$S/panel.sh" --port abc 2>&1); rc=$?
ok "--port abc -> 1 line, exit 1, no traceback" '[ $rc = 1 ] && [ "$(echo "$err" | wc -l)" = 1 ] && ! echo "$err" | grep -q Traceback'
# no browser: static check that body() renders {error} as a warning section
H=$S/lib/panel.html
ok "html: error shown as warning per section" 'grep -q "d&&d.error)return.<pre class=err>" "$H" && grep -q "catch(e){d={error:e.message}}" "$H"'
exit $fail
