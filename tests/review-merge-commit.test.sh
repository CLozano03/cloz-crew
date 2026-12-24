#!/usr/bin/env bash
# Review before merge: only the reviewed commit is merged, and the worker's latest word wins (flow-gates/24). Run: tests/review-merge-commit.test.sh
. "$(dirname "$0")/review-merge.setup.sh"
mkdir -p "$CLOZ_HOME/decisions" # 14-i moves it away
# A review approves only the commit it was briefed with.
brief() { sed -n 's/^Commit: //p' "$CLOZ_DIR/briefs/$1-review.md"; }
again() { echo v2 > "$p/$1-v2.txt"; rep "$1" DONE; fin "$1"; s2=$(git rev-parse "cloz/f/$1"); }
tk 10-e; : > "$SPAWNS"; work 10-e; s1=$(brief 10-e); again 10-e
ok "DONE again while reviewing: no second reviewer yet, brief untouched" '[ "$(n)" = 1 ] && [ "$(brief 10-e)" = "$s1" ]'
rep 10-e-review DONE; fin 10-e-review
ok "old approval merges nothing, the new commit gets its own review" '! merged 10-e && ! merged 10-e-v2 && [ "$(n)" = 2 ] && [ "$(brief 10-e)" = "$s2" ] && [ "$(st 10-e)" = REVIEW ]'
rep 10-e-review DONE; fin 10-e-review
ok "its approval merges" 'merged 10-e-v2 && [ ! -d "$p" ]'
tk 11-f; work 11-f; again 11-f; : > "$SPAWNS"; rep 11-f-review FAIL; fin 11-f-review
ok "old FAIL: no decision, new review" '[ "$(asked 11-f)" = 0 ] && [ "$(n)" = 1 ] && [ "$(brief 11-f)" = "$s2" ]'
tk 12-g; work 12-g; again 12-g; : > "$SPAWNS"; touch -d "-5 min" "$CLOZ_DIR/panes/12-g-review"; fin --dead 12-g-review
ok "old review dies: no decision, new review" '[ "$(asked 12-g)" = 0 ] && [ "$(n)" = 1 ] && [ "$(brief 12-g)" = "$s2" ]'

# A commit that lands while the merge runs is not merged and not forgotten.
tk 13-h; work 13-h; : > "$SPAWNS"
printf '#!/bin/sh\nunset GIT_DIR GIT_INDEX_FILE GIT_WORK_TREE\ngit -C %s commit -q --allow-empty -m sneaked\n' "$p" > "$T/repo/.git/hooks/pre-merge-commit"; chmod +x "$T/repo/.git/hooks/pre-merge-commit"
rep 13-h-review DONE; fin 13-h-review; rm "$T/repo/.git/hooks/pre-merge-commit"
ok "only the reviewed commit is merged; the later one is reviewed" 'merged 13-h && ! git log --format=%s feat/f | grep -qx sneaked && [ -d "$p" ] && [ "$(st 13-h)" = REVIEW ] && [ "$(n)" = 1 ]'

tk 14-i; work 14-i; mv "$CLOZ_HOME/decisions" "$T/dec"; : > "$CLOZ_HOME/decisions"; rep 14-i-review FAIL; fin 14-i-review
rm "$CLOZ_HOME/decisions"; mv "$T/dec" "$CLOZ_HOME/decisions"
ok "a decision that cannot be filed is shown" 'grep -q "ERROR: the decision.*could not be filed: ." <<<"$out"'

# The worker's latest word wins (flow-gates/24): a FAIL, BLOCKED or gate-rejected report holds the work whatever an older review says.
tk 15-j; work 15-j; s1=$(git rev-parse cloz/f/15-j); : > "$SPAWNS"
printf 'AKIA%s\n' ABCDEFGHIJKLMNOP > "$p/key.txt"; rep 15-j DONE; fin 15-j
rep 15-j-review DONE; fin 15-j-review
ok "DONE rejected by policy: old approval merges, commits and re-reviews nothing" '! merged 15-j && [ "$(git rev-parse cloz/f/15-j)" = "$s1" ] && [ -n "$(git -C "$p" status --porcelain)" ] && [ "$(n)" = 0 ] && [ "$(st 15-j)" = BLOCKED ]'
rm "$p/key.txt"; rep 15-j DONE; fin 15-j; rep 15-j-review DONE; fin 15-j-review
ok "a later passing DONE is reviewed and merged" 'merged 15-j'
for s in FAIL BLOCKED; do id=16-$s; tk $id; work $id; : > "$SPAWNS"; rep $id $s; fin $id; rep $id-review DONE; fin $id-review
  ok "worker $s: old approval merges nothing" '! merged $id && [ -d "$p" ] && [ "$(n)" = 0 ] && [ "$(st $id)" = $s ]'; done
tk 17-k; work 17-k; : > "$SPAWNS"; rep 17-k FAIL; fin 17-k; rep 17-k-review DONE; printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/17-k-review.md"; fin 17-k-review
rep 17-k-review DONE; fin 17-k-review
ok "a rejected review does not lift the hold" '! merged 17-k'
tk 18-d; work 18-d; again 18-d; rep 18-d FAIL; fin 18-d; : > "$SPAWNS"; touch -d "-5 min" "$CLOZ_DIR/panes/18-d-review"; fin --dead 18-d-review
ok "old review of held work dies: no new review" '[ "$(n)" = 0 ] && ! merged 18-d'

exit $fail
