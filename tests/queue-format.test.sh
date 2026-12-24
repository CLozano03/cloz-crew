#!/usr/bin/env bash
# What queue.test.sh does not cover: entry format, list output, exit codes, the lock, a closed orchestrator. Run: tests/queue-format.test.sh
set -uo pipefail
. "$(dirname "$0")/env.sh"
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HOME=$T CLOZ_HOME=$T/home CLOZ_JEVOS_CMD=false; mkdir -p "$CLOZ_HOME"; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
git init -q "$T/a"; : > "$T/t.md"; cd "$T/a" || exit 1
printf '#!/usr/bin/env bash\necho "$3" >> "$SPAWNS"; [ -z "${STUB_BG:-}" ] || { sleep 5 >/dev/null 2>&1 & }; sleep "${STUB_SLEEP:-0}"; exit ${STUB_RC:-0}\n' > "$T/stub"; chmod +x "$T/stub"
export CLOZ_SPAWN_CMD=$T/stub SPAWNS=$T/spawns
Q=$CLOZ_HOME/queue D=$CLOZ_HOME/decisions
reset() { rm -rf "$Q" "$D"; : > "$SPAWNS"; }
add() { "$S/queue.sh" add "$T/a" implement tdd "$1" "$T/t.md" "${2:-blocked}"; }
entry() { cat "$Q"/*-"$1".json; }

reset
ok "list: empty" '[ "$("$S/queue.sh" list)" = "queue empty" ] && [ "$("$S/queue.sh")" = "queue empty" ]'
out=$(add e1 $'say "hi" \\ á\x7f')
ok "add: message" '[ "$out" = "QUEUED e1 (say \"hi\" \\ á"$'\''\x7f'\''"). An open orchestrator launches it when the gates allow; or: cloz-spawn --drain" ]'
dir=$(. "$S/lib.sh"; printf %s "$CLOZ_DIR"); t=$(jq .t "$Q"/*-e1.json)
want='{"t":'$t',"dir":"'$dir'","root":"'$T'/a","role":"implement","skill":"tdd","id":"e1","ticket":"'$T'/t.md","reason":"say \"hi\" \\ á\u007f","any":"0"}'
ok "add: entry is one compact JSON line, as jq -c writes it" '[ "$(entry e1)" = "$want" ] && [ "$(entry e1 | wc -l)" = 1 ] && ls "$Q/$t-e1.json" >/dev/null'
ok "add twice: already queued, exit 0" '[ "$(add e1; echo $?)" = "already queued: e1"$'\''\n'\''0 ]'
ln -s t.md "$T/link.md"; "$S/queue.sh" add "$T/a" review code-review e22 "$T/link.md" why >/dev/null
ok "add: the ticket is stored resolved" '[ "$(jq -r .ticket "$Q"/*-e22.json)" = "$T/t.md" ]'
reset; add e1 >/dev/null; sleep 1; add e22-long why >/dev/null
ok "list: aligned columns, oldest first" '[ "$("$S/queue.sh" list)" = "e1        implement  tdd  a  blocked"$'\''\n'\''"e22-long  implement  tdd  a  why" ]'
"$S/queue.sh" nope >"$T/o" 2>"$T/e"; rc=$?
ok "unknown command: usage, exit 2" '[ $rc = 2 ] && [ ! -s "$T/o" ] && [ "$(cat "$T/e")" = "usage: cloz-queue add|list|drain [--auto]" ]'
"$S/queue.sh" add "$T/a" implement >/dev/null 2>&1; ok "add with missing arguments: exit 1" '[ $? = 1 ]'

reset; mkdir -p "$Q"; echo '{bad' > "$Q/1-bad.json"
"$S/queue.sh" list >/dev/null 2>&1; rc=$?; "$S/queue.sh" drain >/dev/null 2>&1; rc2=$?
ok "broken entry: list and drain exit 5 and keep it" '[ $rc = 5 ] && [ $rc2 = 5 ] && [ -f "$Q/1-bad.json" ]'

reset; add l1 >/dev/null
( flock 9; sleep 1; echo released >> "$SPAWNS" ) 9>"$Q/.lock" & sleep 0.2; "$S/queue.sh" drain >/dev/null; wait
ok "drain waits for whoever holds queue/.lock" '[ "$(tr "\n" " " < "$SPAWNS")" = "released l1 " ]'
reset; add l2 >/dev/null; STUB_BG=1 "$S/queue.sh" drain >/dev/null
ok "what a drain launches does not inherit the lock" 'flock -n "$Q/.lock" true'
reset; mkdir -p "$T/orch/briefs"; : > "$T/orch/briefs/r-review.md"; "$S/queue.sh" add "$T/a" review code-review r-review "$T/orch/briefs/r-review.md" x >/dev/null
STUB_BG=1 "$S/queue.sh" drain >/dev/null
ok "nor the task lock of a review" 'grep -qx r-review "$SPAWNS" && flock -n "$T/orch/locks/r" true'

reset; add c1 >/dev/null; sleep 1; add c2 >/dev/null
STUB_SLEEP=1 bash -c '"$0/queue.sh" drain --auto >/dev/null 2>&1; :' "$S" & p=$!
for _ in $(seq 100); do [ -s "$SPAWNS" ] && break; sleep 0.05; done; kill -9 $p; wait $p 2>/dev/null
flock "$Q/.lock" true
ok "auto drain stops when its caller has closed" '[ "$(cat "$SPAWNS")" = c1 ] && ls "$Q"/*-c2.json >/dev/null'

reset; add f1 >/dev/null; t=$(jq .t "$Q"/*.json); STUB_RC=1 "$S/queue.sh" drain >/dev/null
ok "decision filed for a failure: context and entry" 'grep -qx "implement/tdd in $T/a, queued $(date -d @$t "+%F %H:%M"). Ticket: $T/t.md" "$D"/*.md &&
  [ "$(jq -r .fail_dec "$Q"/*.json).md" = "$(basename "$D"/*.md)" ] && [ "$(jq -r "keys_unsorted[-1]" "$Q"/*.json)" = fail_dec ]'
exit $fail
