#!/usr/bin/env bash
# finish.sh automatic fix: one per report, even when repeated, concurrent, killed or refused. Run: tests/autofix-once.test.sh
. "$(dirname "$0")/autofix.setup.sh"
feature x; mv "$d/01-x.md" "$d/01-s.md"; dx=$d; feature y; mv "$d/01-y.md" "$d/01-s.md"; dy=$d
cp "$CLOZ_DIR/meta/01-x.json" "$CLOZ_DIR/meta/01-s.json"; mkdir -p "$CLOZ_DIR/tickets"
echo "$dx/01-s.md" > "$CLOZ_DIR/tickets/01-s"; review 01-s FAIL
echo "$dy/01-s.md" > "$CLOZ_DIR/tickets/01-s"; rm "$CLOZ_DIR/done/01-s-review"; review 01-s FAIL
ok "same-named tickets each get one fix, with distinct ids" '[ "$(n)" = 2 ] && [ -f "$dx/02-fix-s.md" ] && [ -f "$dy/03-fix-s.md" ] && ! asked 01-s'

feature p; printf 'STATUS: FAIL\n' > "$CLOZ_DIR/inbox/01-p-review.md"
STUB_SLEEP=1 "$S/finish.sh" 01-p-review >/dev/null 2>&1 & p=$!
# the second starts while the first is launching
until [ -s "$SPAWNS" ] || ! kill -0 $p 2>/dev/null; do sleep 0.05; done
"$S/finish.sh" 01-p-review >/dev/null 2>&1; wait
ok "same report at once: one fix, no decision" '[ "$(n)" = 1 ] && ! asked 01-p'

feature k; printf 'STATUS: FAIL\n' > "$CLOZ_DIR/inbox/01-k-review.md"
STUB_SLEEP=30 timeout -s KILL 20 "$S/finish.sh" 01-k-review >/dev/null 2>&1 & p=$!
# kill once the spawner is running (timeout leads its process group, so finish.sh and the spawner die with it)
until [ -s "$SPAWNS" ] || ! kill -0 $p 2>/dev/null; do sleep 0.05; done
kill -KILL -- -$p 2>/dev/null; wait $p 2>/dev/null; out=$("$S/finish.sh" 01-k-review 2>&1)
ok "killed mid-launch: no second fix, human asked about that fix" '[ "$(n)" = 1 ] && asked 01-k && grep -rq "02-fix-k may already" "$CLOZ_HOME/decisions" && ! echo "$out" | grep -q "^AUTO FIX"'

feature r; STUB_RC=1 review 01-r FAIL
ok "refused launch leaves no fix ticket" '[ ! -e "$d/02-fix-r.md" ]'
: > "$SPAWNS"; rm "$CLOZ_DIR/done/01-r-review"; review 01-r FAIL
ok "after a refusal a later automatic fix runs" '[ "$(n)" = 1 ] && echo "$out" | grep -q "^AUTO FIX: launched"'
exit $fail
