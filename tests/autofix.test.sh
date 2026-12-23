#!/usr/bin/env bash
# finish.sh: a review FAIL launches one fix worker. Isolated HOME/CLOZ_HOME, spawn stubbed; no herdr needed.
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HOME=$T CLOZ_HOME=$T/home; unset CLOZ_ORCH_DIR CLOZ_AUTO_FIX CLOZ_ANY_TICKET; mkdir -p "$CLOZ_HOME"; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cd "$T" && git init -q repo && cd repo; . "$S/lib.sh"
printf '#!/usr/bin/env bash\necho "$*" >> "$SPAWNS"; sleep "${STUB_SLEEP:-0}"; exit ${STUB_RC:-0}\n' > "$T/spawn-stub"; chmod +x "$T/spawn-stub"
export CLOZ_SPAWN_CMD=$T/spawn-stub SPAWNS=$T/spawns; mkdir -p "$CLOZ_DIR/meta"
feature() { # name -> approved feature with ticket 01-<name>, its worker's meta
  d=$T/repo/.scratch/$1/issues; mkdir -p "$d"; : > "$d/../spec.md"; printf 'spec\ntickets\n' > "$d/../.approved"
  printf '# 01\nScope: src/\nBlocked by: None\n- [ ] x\n' > "$d/01-$1.md"
  echo '{"profile":"implement","skill":"cloz-implement"}' > "$CLOZ_DIR/meta/01-$1.json"; : > "$SPAWNS"; }
review() { # id status -> report + finish; output in $out
  printf 'STATUS: %s\nNOTES: bug\n' "$2" > "$CLOZ_DIR/inbox/$1-review.md"; out=$("$S/finish.sh" "$1-review" 2>&1); }
asked() { grep -rqs "Review of $1 " "$CLOZ_HOME/decisions"; }
n() { wc -l < "$SPAWNS"; }

feature a; review 01-a FAIL; t=$d/02-fix-a.md
ok "FAIL creates a valid fix ticket" '"$S/ticket-check.sh" "$t" >/dev/null 2>&1'
ok "ticket points to original and report, keeps Scope" 'grep -q "^Fix-of: $d/01-a.md" "$t" && grep -q "inbox/01-a-review.md" "$t" && grep -qx "Scope: src/" "$t"'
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
feature x; mv "$d/01-x.md" "$d/01-s.md"; dx=$d; feature y; mv "$d/01-y.md" "$d/01-s.md"; dy=$d
cp "$CLOZ_DIR/meta/01-x.json" "$CLOZ_DIR/meta/01-s.json"; mkdir -p "$CLOZ_DIR/tickets"
echo "$dx/01-s.md" > "$CLOZ_DIR/tickets/01-s"; review 01-s FAIL
echo "$dy/01-s.md" > "$CLOZ_DIR/tickets/01-s"; rm "$CLOZ_DIR/done/01-s-review"; review 01-s FAIL
ok "same-named tickets each get one fix, with distinct ids" '[ "$(n)" = 2 ] && [ -f "$dx/02-fix-s.md" ] && [ -f "$dy/03-fix-s.md" ] && ! asked 01-s'

feature p; printf 'STATUS: FAIL\n' > "$CLOZ_DIR/inbox/01-p-review.md"
STUB_SLEEP=1 "$S/finish.sh" 01-p-review >/dev/null 2>&1 & STUB_SLEEP=1 "$S/finish.sh" 01-p-review >/dev/null 2>&1; wait
ok "same report at once: one fix, no decision" '[ "$(n)" = 1 ] && ! asked 01-p'

feature k; printf 'STATUS: FAIL\n' > "$CLOZ_DIR/inbox/01-k-review.md"
STUB_SLEEP=5 timeout -s KILL 2 "$S/finish.sh" 01-k-review >/dev/null 2>&1; out=$("$S/finish.sh" 01-k-review 2>&1)
ok "killed mid-launch: no second fix, human asked about that fix" '[ "$(n)" = 1 ] && asked 01-k && grep -rq "02-fix-k may already" "$CLOZ_HOME/decisions" && ! echo "$out" | grep -q "^AUTO FIX"'

feature r; STUB_RC=1 review 01-r FAIL
ok "refused launch leaves no fix ticket" '[ ! -e "$d/02-fix-r.md" ]'
: > "$SPAWNS"; rm "$CLOZ_DIR/done/01-r-review"; review 01-r FAIL
ok "after a refusal a later automatic fix runs" '[ "$(n)" = 1 ] && echo "$out" | grep -q "^AUTO FIX: launched"'
exit $fail
