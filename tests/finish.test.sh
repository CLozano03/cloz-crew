#!/usr/bin/env bash
# Tests for finish.sh (shared by cloz-await and the crew-inbox push extension). Isolated CLOZ_HOME; no herdr needed.
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home; mkdir -p "$CLOZ_HOME"; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cd "$T" && git init -q repo && cd repo; . "$S/lib.sh"
printf 'STATUS: DONE\nCHECKS: tests → pass\nNOTES: ok\n' > "$CLOZ_DIR/inbox/d1.md"
out=$("$S/finish.sh" d1 2>&1)
ok "prints the report" 'echo "$out" | grep -q "^STATUS: DONE"'
ok "no NOTIFY on DONE" '! echo "$out" | grep -q NOTIFY'
ok "second call is silent (idempotent)" '[ -z "$("$S/finish.sh" d1 2>&1)" ]'
sleep 1; printf 'STATUS: FAIL\nNOTES: again\n' > "$CLOZ_DIR/inbox/d1.md"
out=$("$S/finish.sh" d1 2>&1)
ok "changed report is delivered again" 'echo "$out" | grep -q "^NOTIFY HUMAN: Worker d1 reported FAIL"'
ok "missing report fails" '! "$S/finish.sh" nope 2>/dev/null'
ok "--dead prints NOTIFY + payload" 'o=$("$S/finish.sh" --dead x1 2>&1); echo "$o" | grep -q "^NOTIFY HUMAN: Worker x1 died" && echo "$o" | grep -q questions'
# --- report gate
printf 'STATUS: DONE\nNOTES: trust me\n' > "$CLOZ_DIR/inbox/g1.md"; out=$("$S/finish.sh" g1 2>&1)
ok "DONE without evidence -> BLOCKED (policy) + NOTIFY" 'echo "$out" | grep -q "^STATUS: BLOCKED (policy: DONE without evidence" && echo "$out" | grep -q "^NOTIFY HUMAN"'
printf 'CHANGED: x\n' > "$CLOZ_DIR/inbox/g2.md"; out=$("$S/finish.sh" g2 2>&1)
ok "report without STATUS -> BLOCKED (policy) + NOTIFY" 'echo "$out" | grep -q "^STATUS: BLOCKED (policy: missing or invalid STATUS" && echo "$out" | grep -q "^NOTIFY HUMAN"'
printf 'STATUS: DONE\nEVIDENCE: commit abc123\n' > "$CLOZ_DIR/inbox/g3.md"; out=$("$S/finish.sh" g3 2>&1)
ok "DONE with EVIDENCE passes silently" '! echo "$out" | grep -q "NOTIFY\|policy"'
exit $fail
