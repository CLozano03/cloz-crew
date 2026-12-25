#!/usr/bin/env bash
# Tests for the NOTIFY HUMAN behaviour. Isolated CLOZ_HOME; no herdr needed. Run: tests/notify.test.sh
set -uo pipefail
. "$(dirname "$0")/env.sh"
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
unset CLOZ_PUSH; export CLOZ_HOME=$T/home; mkdir -p "$CLOZ_HOME"; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cd "$T" && git init -q repo && cd repo
# decide pending --json
ok "pending empty prints nothing" '[ -z "$("$S/decide.sh" pending --json)" ]'
id=$("$S/decide.sh" new --from w1 --title "Pick DB" --ctx c --opt "A: sqlite" --opt "B: pg" --rec B)
out=$("$S/decide.sh" pending --json)
ok "pending has NOTIFY HUMAN marker" 'echo "$out" | head -1 | grep -q "^NOTIFY HUMAN"'
ok "pending json is valid with 2 options, rec flagged" 'echo "$out" | tail -1 | jq -e ".questions[0].options as \$o|(\$o|length)==2 and (\$o[1].label|test(\"Recommended\"))" >/dev/null'
# await on a queued worker returns immediately with QUEUED + marker + decisions
. "$S/lib.sh"
"$S/queue.sh" add "$root" implement tdd q1 "$S/lib.sh" "QUOTA BLOCK: test"
SECONDS=0; out=$(timeout 20 "$S/await.sh" q1 2>&1); rc=$?
ok "await queued returns fast" '[ $rc = 0 ] && [ $SECONDS -lt 10 ]'
ok "await queued says QUEUED" 'echo "$out" | grep -q "^q1: QUEUED"'
ok "await queued prints NOTIFY HUMAN + payload" 'echo "$out" | grep -q "^NOTIFY HUMAN: Worker q1" && echo "$out" | grep -q "\"questions\""'
ok "await includes pending decisions" 'echo "$out" | grep -q "pending decisions" && echo "$out" | grep -q "Pick DB"'
# await FAIL report
printf 'STATUS: FAIL\nNOTES: x\n' > "$CLOZ_DIR/inbox/f1.md"
out=$("$S/await.sh" f1 2>&1)
ok "await FAIL notifies" 'echo "$out" | grep -q "^NOTIFY HUMAN: Worker f1 reported FAIL"'
exit $fail
