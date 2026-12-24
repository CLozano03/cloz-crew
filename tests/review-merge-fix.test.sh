#!/usr/bin/env bash
# Fix or accept a failed review (flow-gates/03), and reviews nobody runs. Run: tests/review-merge-fix.test.sh
. "$(dirname "$0")/review-merge.setup.sh"
# Fix or accept a failed review (flow-gates/03).
feature_g
tk 01-w; tk 02-v 01; fixable 01-w
gwork 01-w; wp=$p; : > "$SPAWNS"; rep 01-w-review FAIL; fin 01-w-review
ok "failed review of unmerged work: one automatic fix, no decision" '[ -f "$F/03-fix-w.md" ] && grep -q "implement cloz-implement 03-fix-w" "$SPAWNS" && [ "$(asked 01-w)" = 0 ]'
gwork 03-fix-w; fp=$p
ok "the fix starts from the ticket branch" '[ -f "$fp/01-w.txt" ] && ! in_g 01-w && ! in_g 03-fix-w'
ok "its review is briefed on the whole diff" 'grep -q "diff $(git rev-parse feat/g) " "$CLOZ_DIR/briefs/03-fix-w-review.md"'
rep 03-fix-w-review DONE; fin 03-fix-w-review
ok "fix approved: both merged, both worktrees dropped" 'in_g 01-w && in_g 03-fix-w && [ ! -d "$wp" ] && [ ! -d "$fp" ]'
ok "both done, dependent ready" '[ "$(st 01-w)" = DONE ] && [ "$(st 03-fix-w)" = DONE ] && [ "$(st 02-v)" = READY ]'

tk 04-u; fixable 04-u; gwork 04-u; wp=$p; rep 04-u-review FAIL; fin 04-u-review; fx=$(ls "$F" | grep fix-u); fx=${fx%.md}
gwork "$fx"; fp=$p; : > "$SPAWNS"; rep "$fx-review" FAIL; fin "$fx-review"
ok "failed review of the fix: nothing merged, one decision, no second fix" '! in_g 04-u && [ "$(asked "$fx")" = 1 ] && [ "$(n)" = 0 ] && [ "$(asked 04-u)" = 0 ]'
ans "$fx" accept
ok "accepting the fix merges both" 'in_g 04-u && in_g "$fx" && [ ! -d "$wp" ] && [ ! -d "$fp" ] && [ "$(st 04-u)" = DONE ]'

tk 06-acc; tk 07-dep 06; gwork 06-acc; wp=$p; rep 06-acc-review FAIL; fin 06-acc-review; ans 06-acc accept
ok "accept merges the reviewed work and frees dependents" 'in_g 06-acc && [ ! -d "$wp" ] && [ "$(st 06-acc)" = DONE ] && [ "$(st 07-dep)" = READY ]'
tk 08-drop; gwork 08-drop; rep 08-drop-review FAIL; fin 08-drop-review; ans 08-drop drop
ok "drop merges nothing and keeps the branch" '! in_g 08-drop && git rev-parse -q --verify cloz/g/08-drop >/dev/null && [ "$(st 08-drop)" = HELD ]'
tk 09-old; gwork 09-old; rep 09-old-review FAIL; fin 09-old-review; old=$(dec 09-old)
echo newer > "$p/newer.txt"; rep 09-old DONE; fin 09-old; out=$("$S/decide.sh" answer "$old" accept 2>&1)
ok "accept about an older report merges nothing" '! in_g 09-old && ! in_g newer && grep -q "NOT MERGED" <<<"$out"'
tk 10-clash; gwork 10-clash; rep 10-clash-review FAIL; fin 10-clash-review
(cd "$CLOZ_DIR/wt/_feat-g" && echo other > 10-clash.txt && git add . && git commit -qm other); ans 10-clash accept
ok "accept with a merge conflict: blocked, human told" 'grep -q "^NOTIFY" <<<"$out" && [ "$(st 10-clash)" = BLOCKED ] && [ -d "$p" ]'

tk 11-pol; tk 12-after 11; p=$("$S/wt.sh" new g 11-pol); printf 'AKIA%s\n' ABCDEFGHIJKLMNOP > "$p/key.txt"; rep 11-pol DONE; fin 11-pol
ok "DONE blocked by policy: not done, dependent waits" '[ "$(st 11-pol)" = BLOCKED ] && [ "$(st 12-after)" = WAITING ]'
tk 13-mc; tk 14-after 13; p=$("$S/wt.sh" new g 13-mc); echo mine > "$p/mc.txt"; (cd "$CLOZ_DIR/wt/_feat-g" && echo theirs > mc.txt && git add . && git commit -qm mc); rep 13-mc DONE; CLOZ_AUTO_REVIEW=0 fin 13-mc
ok "DONE blocked by a merge conflict: not done, dependent waits" '[ "$(st 13-mc)" = BLOCKED ] && [ "$(st 14-after)" = WAITING ]'
"$S/status.sh" "$F" --detail > "$T/detail"
ok "a ticket held by its worker report says so" 'grep -q "^11-pol .*worker report BLOCKED" "$T/detail" && ! grep -q "^11-pol .*review" "$T/detail"'

# A review nobody runs is found.
printf '#!/bin/sh\nkill -9 $PPID\n' > "$T/killer"; chmod +x "$T/killer"
tk 15-kill; : > "$SPAWNS"
p=$("$S/wt.sh" new g 15-kill); echo k > "$p/k.txt"; rep 15-kill DONE; CLOZ_SPAWN_CMD=$T/killer fin 15-kill
ok "finish.sh killed before the reviewer: nothing runs" '[ "$(st 15-kill)" = REVIEW ] && [ ! -f "$CLOZ_DIR/panes/15-kill-review" ]'
"$S/finish.sh" --orphans >/dev/null 2>&1
ok "and the review is launched again" 'grep -q "15-kill-review" "$SPAWNS" && [ -f "$CLOZ_DIR/panes/15-kill-review" ]'
: > "$SPAWNS"; "$S/finish.sh" --orphans >/dev/null 2>&1
ok "only once, and never for one already asked about" '[ "$(n)" = 0 ]'
exit $fail
