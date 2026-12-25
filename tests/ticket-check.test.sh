#!/usr/bin/env bash
# Tests for the ticket gate (scripts/ticket-check.sh) and its use in cloz-spawn. No herdr needed. Run: tests/ticket-check.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home; mkdir -p "$CLOZ_HOME"; unset HERDR_ENV CLOZ_ANY_TICKET; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cd "$T" && git init -q repo && cd repo
I=.scratch/feat/issues; mkdir -p "$I"; echo spec > .scratch/feat/spec.md; printf 'spec\ntickets\n' > .scratch/feat/.approved
printf '# 01: a\n\n**Blocked by:** None (can start immediately)\n\n- [ ] works\n' > "$I/01-a.md"
printf '# 02: b\n\n- [ ] works\n' > "$I/02-b.md"                                   # no Blocked by
printf '# 03: c\n\n**Blocked by:** 01\n' > "$I/03-c.md"                             # no checkbox
printf '# x\n\n**Blocked by:** None\n\n- [ ] y\n' > loose.md                        # valid shape, wrong place
rc() { "$@" >/dev/null 2>&1; echo $?; }
ok "valid ticket passes"                  '[ "$(rc "$S/ticket-check.sh" "$I/01-a.md")" = 0 ]'
ok "missing Blocked by fails (6)"         '[ "$(rc "$S/ticket-check.sh" "$I/02-b.md")" = 6 ]'
ok "missing checkbox fails (6)"           '[ "$(rc "$S/ticket-check.sh" "$I/03-c.md")" = 6 ]'
ok "file outside .scratch fails (6)"      '[ "$(rc "$S/ticket-check.sh" loose.md)" = 6 ]'
ok "missing file fails (6)"               '[ "$(rc "$S/ticket-check.sh" nope.md)" = 6 ]'
out=$("$S/ticket-check.sh" "$I" 2>&1)
ok "dir with bad tickets fails and names them" 'echo "$out" | grep -q "02-b.md: no .Blocked by"'
mkdir -p .scratch/ns/issues; cp "$I/01-a.md" .scratch/ns/issues/
ok "missing spec.md fails (6) with reason" '[ "$(rc "$S/ticket-check.sh" .scratch/ns/issues/01-a.md)" = 6 ] ; o=$("$S/ticket-check.sh" .scratch/ns/issues 2>&1); echo "$o" | grep -q "no spec.md"'
ok "spawn without spec.md exits 6" '[ "$(rc "$S/spawn.sh" implement tdd t1 .scratch/ns/issues/01-a.md)" = 6 ]'
echo s > .scratch/ns/spec.md
ok "unapproved spec/tickets fails (6) with reason" '[ "$(rc "$S/ticket-check.sh" .scratch/ns/issues/01-a.md)" = 6 ]; o=$("$S/ticket-check.sh" .scratch/ns/issues 2>&1); echo "$o" | grep -q "not approved"'
ok "phase: tickets before spec refused (6)" '[ "$(rc "$S/phase.sh" approve tickets ns)" = 6 ]'
ok "phase: approve spec, then tickets" '"$S/phase.sh" approve spec ns >/dev/null && "$S/phase.sh" approve tickets ns >/dev/null && grep -qx tickets .scratch/ns/.approved'
ok "spec.md present passes (0)" '[ "$(rc "$S/ticket-check.sh" .scratch/ns/issues/01-a.md)" = 0 ]'
rm "$I/02-b.md" "$I/03-c.md"
ok "dir with only valid tickets passes"   '[ "$(rc "$S/ticket-check.sh" "$I")" = 0 ]'
t() { printf '# t\n\n**Blocked by:** %s\n\n- [ ] y\n' "$2" > "$I/$1.md"; }
why() { "$S/ticket-check.sh" "$I/$1.md" 2>&1 || true; }
t 04-d 07
ok "unknown blocker fails (6) with reason" '[ "$(rc "$S/ticket-check.sh" "$I/04-d.md")" = 6 ]; why 04-d | grep -q "no ticket 07"'
t 04-d "01, 05"; t 05-e 04
ok "cycle fails (6) with reason"           '[ "$(rc "$S/ticket-check.sh" "$I/05-e.md")" = 6 ]; why 05-e | grep -q "dependency cycle"'
t 04-d 04
ok "self-blocked ticket is a cycle"        'why 04-d | grep -q "dependency cycle"'
t 04-d 01; t 05-e "01, 04"
ok "shared blocker is not a cycle"         '[ "$(rc "$S/ticket-check.sh" "$I")" = 0 ]'
out=$(CLOZ_ANY_TICKET=1 "$S/ticket-check.sh" loose.md 2>&1)
ok "CLOZ_ANY_TICKET=1 bypasses with warning" 'echo "$out" | grep -q "skipped"'
ok "spawn rejects a loose ticket before any pane (6)" '[ "$(rc "$S/spawn.sh" implement tdd t1 loose.md)" = 6 ]'
ok "spawn wrong arg count is usage (2)"   '[ "$(rc "$S/spawn.sh" implement tdd)" = 2 ]'
ok "spawn with a valid ticket passes the gate (then stops: not in herdr, 1)" '[ "$(rc "$S/spawn.sh" implement tdd t1 "$I/01-a.md")" = 1 ]'
t 04-d 01; sp() { "$S/spawn.sh" --force implement tdd 04-d "$I/04-d.md" 2>&1; }
ok "spawn refuses a ticket whose blocker is not DONE (6), even with --force" 'out=$(sp); [ $? = 6 ] && [[ $out == *"blocked by 01-a (READY)"* ]]'
ok "CLOZ_ANY_TICKET=1 allows it (then stops: not in herdr, 1)" 'out=$(CLOZ_ANY_TICKET=1 sp); [ $? = 1 ] && [[ $out == *"not inside herdr"* ]]'
D=$(. "$S/lib.sh" && echo "$CLOZ_DIR"); mkdir -p "$D/inbox"; printf 'STATUS: DONE\nCHECKS: x\n' > "$D/inbox/01-a.md"
ok "spawn passes the gate once the blocker is DONE (then stops: not in herdr, 1)" 'out=$(sp); [ $? = 1 ] && [[ $out == *"not inside herdr"* ]]'
for r in '**Review:** no' '**Review:** no ()' '**Review:** no ( )'; do cp "$I/01-a.md" "$I/04-d.md"; echo "$r" >> "$I/04-d.md"
  ok "'$r' without reason fails (6)" '[ "$(rc "$S/ticket-check.sh" "$I/04-d.md")" = 6 ]'; done
cp "$I/01-a.md" "$I/04-d.md"; echo '**Review:** no (docs only)' >> "$I/04-d.md"
ok "Review: no with a reason passes" '[ "$(rc "$S/ticket-check.sh" "$I/04-d.md")" = 0 ]'
exit $fail
