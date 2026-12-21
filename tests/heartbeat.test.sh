#!/usr/bin/env bash
# heartbeat.sh: silent worker -> ping, ping, one decision; signal resets; reported/waiting workers untouched. Fake herdr, isolated CLOZ_HOME.
set -uo pipefail
R=$(cd "$(dirname "$0")" && pwd); S=$R/../scripts; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }; fail=0
export CLOZ_HOME=$T/home CLOZ_JEVOS_CMD=false CLOZ_SILENT_MIN=20; unset HERDR_ENV CLOZ_ORCH_DIR
mkdir -p "$T/bin"; printf '#!/bin/sh\necho "$@" >> %s/herdr.log\n' "$T" > "$T/bin/herdr"; chmod +x "$T/bin/herdr"; PATH=$T/bin:$PATH
cd "$T" && git init -q r && cd r; . "$S/lib.sh"; mkdir -p "$CLOZ_DIR/panes" "$CLOZ_DIR/log" "$CLOZ_DIR/inbox"
for w in quiet done1; do echo %1 > "$CLOZ_DIR/panes/$w"; touch -d '1 hour ago' "$CLOZ_DIR/panes/$w"; done
echo STATUS: DONE > "$CLOZ_DIR/inbox/done1.md"
age() { read -r n _ < "$1"; echo "$n $(( $(date +%s) - 1800 ))" > "$1"; }  # last ping 30 min ago
hb() { "$S/heartbeat.sh"; }; pings() { grep -c "agent prompt" "$T/herdr.log" 2>/dev/null || echo 0; }
hb >/dev/null; ok "silent worker gets ping 1, reported one is skipped" '[ "$(pings)" = 1 ] && grep -q quiet "$T/herdr.log"'
hb >/dev/null; ok "same window: no second ping" '[ "$(pings)" = 1 ]'
age "$CLOZ_DIR/heartbeat/quiet"; hb >/dev/null; ok "next window: ping 2" '[ "$(pings)" = 2 ]'
age "$CLOZ_DIR/heartbeat/quiet"; out=$(hb)
ok "after max pings: one decision, no more pings" 'echo "$out" | grep -q "decision filed" && [ "$(pings)" = 2 ] && [ "$("$S/decide.sh" list --no-sweep --project all | grep -c "quiet silent")" = 1 ]'
age "$CLOZ_DIR/heartbeat/quiet"; hb >/dev/null; ok "no duplicate decision" '[ "$("$S/decide.sh" list --no-sweep --project all | grep -c "quiet silent")" = 1 ]'
echo "00:00 SIGO x" >> "$CLOZ_DIR/log/quiet.log"; hb >/dev/null; ok "new signal resets state, no ping" '[ ! -f "$CLOZ_DIR/heartbeat/quiet" ] && [ "$(pings)" = 2 ]'
exit $fail
