#!/usr/bin/env bash
# finish.sh: a review FAIL launches one fix worker. Isolated HOME/CLOZ_HOME, spawn stubbed; no herdr needed. Run: tests/autofix.test.sh
. "$(dirname "$0")/autofix.setup.sh"
feature a; review 01-a FAIL; t=$d/02-fix-a.md
ok "FAIL creates a valid fix ticket" '"$S/ticket-check.sh" "$t" >/dev/null 2>&1'
ok "ticket points to original and report, keeps Scope" 'grep -q "^Fix-of: $d/01-a.md" "$t" && grep -q "inbox/01-a-review.md" "$t" && grep -qx "Scope: src/" "$t"'
ok "asks for root cause, search, fix in scope, searched and left" 'grep -q "root cause of each finding" "$t" && grep -q "other places with the same cause and fixed those inside the original scope" "$t" && grep -q "what was searched and what was left" "$t"'
ok "launched with the original profile and skill" '[ "$(cat "$SPAWNS")" = "implement cloz-implement 02-fix-a $t" ]'
ok "no decision" '! asked 01-a && ! echo "$out" | grep -q "^NOTIFY"'
ok "message says launched" 'echo "$out" | grep -q "^AUTO FIX: launched 02-fix-a.*do not start"'
"$S/finish.sh" 01-a-review >/dev/null 2>&1; rm "$CLOZ_DIR/done/01-a-review"; "$S/finish.sh" 01-a-review >/dev/null 2>&1
ok "same report twice: one fix, no decision" '[ "$(n)" = 1 ] && [ "$(ls "$d" | wc -l)" = 2 ] && ! asked 01-a'
: > "$SPAWNS"; review 02-fix-a FAIL
ok "failed review of a fix: human, no second fix" 'asked 02-fix-a && [ "$(n)" = 0 ] && [ "$(ls "$d" | wc -l)" = 2 ]'

feature b; review 01-b BLOCKED
ok "BLOCKED review asks" 'asked 01-b && [ "$(n)" = 0 ]'
feature c; rm "$d/01-c.md"; review 01-c FAIL
ok "original ticket missing asks" 'asked 01-c && [ "$(n)" = 0 ]'
feature e; STUB_RC=1 review 01-e FAIL
ok "refused launch asks" 'asked 01-e && ! echo "$out" | grep -q "^AUTO FIX"'
feature f; STUB_RC=4 review 01-f FAIL
ok "queued launch does not ask" '! asked 01-f && echo "$out" | grep -q "^AUTO FIX: queued 02-fix-f"'
feature g; CLOZ_AUTO_FIX=0 review 01-g FAIL
ok "CLOZ_AUTO_FIX=0 asks" 'asked 01-g && [ "$(n)" = 0 ] && [ ! -e "$d/02-fix-g.md" ]'
feature h; rm "$d/../.approved"; review 01-h FAIL
ok "invalid fix ticket (unapproved feature) asks, leaves none" 'asked 01-h && [ "$(n)" = 0 ] && [ ! -e "$d/02-fix-h.md" ]'
exit $fail
