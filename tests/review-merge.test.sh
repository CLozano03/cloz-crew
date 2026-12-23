#!/usr/bin/env bash
# Review before merge (flow-gates/02): a DONE stays on its branch until the review of that exact commit says DONE. Real commands,
# temp repo and state, stubbed spawn, no herdr.
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
unset CLOZ_DIR CLOZ_ORCH_DIR CLOZ_AUTO_REVIEW CLOZ_AUTO_FIX HERDR_ENV
export CLOZ_HOME=$T/home CLOZ_JEVOS_CMD=/bin/true GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
# Like spawn.sh, a launched worker leaves a pane record; the fake herdr keeps the real one out of the test.
printf '#!/usr/bin/env bash\necho "$*" >> "$SPAWNS"; [ "${STUB_RC:-0}" != 0 ] || { d=${4%%/briefs/*}; mkdir -p "$d/panes"; echo p > "$d/panes/$3"; }; exit ${STUB_RC:-0}\n' > "$T/stub"; chmod +x "$T/stub"
mkdir "$T/bin"; printf '#!/bin/sh\nexit 1\n' > "$T/bin/herdr"; chmod +x "$T/bin/herdr"; export PATH=$T/bin:$PATH
export CLOZ_SPAWN_CMD=$T/stub SPAWNS=$T/spawns; : > "$SPAWNS"
cd "$T" && git init -q -b develop repo && cd repo && echo base > a.txt && git add a.txt && git commit -qm init; . "$S/lib.sh"
I=$PWD/.scratch/f/issues; mkdir -p "$I"
tk() { printf '# %s\n**Blocked by:** %s\n- [ ] x\n' "$1" "${2:-None}" > "$I/$1.md"; }
tk 01-a; tk 02-b 01
rep() { sleep 0.01; printf 'STATUS: %s\nCHECKS: ok\n' "$2" > "$CLOZ_DIR/inbox/$1.md"; rm -f "$CLOZ_DIR/done/$1"; }
fin() { out=$("$S/finish.sh" "$@" 2>&1); }
work() { p=$("$S/wt.sh" new f "$1"); echo "${2:-$1}" > "$p/${3:-$1}.txt"; rep "$1" DONE; fin "$1"; }
st() { "$S/status.sh" "$I" --json | jq -r ".tickets[]|select(.ticket==\"$1\").state"; }
merged() { git cat-file -e "feat/f:$1.txt" 2>/dev/null; }
asked() { grep -l "^from: $1-review" "$CLOZ_HOME"/decisions/*.md 2>/dev/null | wc -l; }
n() { wc -l < "$SPAWNS"; }

work 01-a
sha=$(git rev-parse cloz/f/01-a)
ok "DONE: not merged, worktree and branch kept" '! merged 01-a && [ -d "$p" ] && [ -n "$sha" ]'
ok "leftovers committed before the commit is recorded" '[ -z "$(git -C "$p" status --porcelain)" ] && git cat-file -e "$sha:01-a.txt"'
b=$CLOZ_DIR/briefs/01-a-review.md
ok "brief names branch, worktree, commit" 'grep -qx "Branch: cloz/f/01-a" "$b" && grep -qx "Worktree: $p" "$b" && grep -qx "Commit: $sha" "$b" && [ "$(n)" = 1 ]'
ok "status: in review, not done, dependent waits" '[ "$(st 01-a)" = REVIEW ] && [ "$(st 02-b)" = WAITING ]'
o=$("$S/status.sh" "$I"); d=$("$S/status.sh" "$I" --detail)
ok "summary, next step and detail" '[[ $o == *"0/2 listos"*"1 en revisión (01)"* && $o == *"Siguiente: esperar review de 01"* ]] && grep -Eq "^01-a +REVIEW" <<<"$d"'
ok "cleanup keeps it (gc, drop)" '"$S/wt.sh" gc >/dev/null; ! "$S/wt.sh" drop 01-a 2>/dev/null && [ -d "$p" ]'
echo more > "$p/late.txt"; rep 01-a-review DONE; fin 01-a-review
ok "moved branch: nothing merged, new review of the new commit" '! merged 01-a && [ "$(n)" = 2 ] && grep -qx "Commit: $(git rev-parse cloz/f/01-a)" "$b" && [ "$(st 01-a)" = REVIEW ]'
rep 01-a-review DONE; fin 01-a-review
ok "approval merges and drops the worktree" 'merged 01-a && merged late && [ ! -d "$p" ] && ! git rev-parse -q --verify cloz/f/01-a >/dev/null'
ok "then done, dependent ready" '[ "$(st 01-a)" = DONE ] && [ "$(st 02-b)" = READY ]'

for s in FAIL BLOCKED; do id=03-$s; tk $id; work $id; rep $id-review $s; : > "$SPAWNS"; fin $id-review
  ok "review $s: no merge, one decision, no fix, HELD" '! merged $id && [ -d "$p" ] && [ "$(asked $id)" = 1 ] && [ "$(n)" = 0 ] && [ "$(st $id)" = HELD ]'; done
"$S/wt.sh" merge 03-FAIL >/dev/null
"$S/decide.sh" answer "$(basename "$(grep -l '^from: 03-FAIL-review' "$CLOZ_HOME"/decisions/*.md)" .md)" accept >/dev/null
ok "accepted and merged by hand: done" '[ "$(st 03-FAIL)" = DONE ]'
tk 04-r; work 04-r; printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/04-r-review.md"; fin 04-r-review
ok "review rejected by the gates: one decision, no form" '! merged 04-r && [ "$(asked 04-r)" = 1 ] && ! grep -q "^NOTIFY" <<<"$out" && [ "$(st 04-r)" = HELD ]'
tk 05-d; work 05-d; mkdir -p "$CLOZ_DIR/panes"; echo p > "$CLOZ_DIR/panes/05-d-review"; touch -d '-5 min' "$CLOZ_DIR/panes/05-d-review"
fin --dead 05-d-review
ok "dead review: no merge, one decision" '! merged 05-d && [ "$(asked 05-d)" = 1 ] && [ "$(st 05-d)" = HELD ]'
tk 06-n; STUB_RC=1 work 06-n
ok "review not launched: one decision" '! merged 06-n && [ "$(asked 06-n)" = 1 ] && [ "$(st 06-n)" = HELD ]'
tk 07-q; STUB_RC=4 work 07-q
ok "queued review just waits" '! merged 07-q && [ "$(asked 07-q)" = 0 ] && [ "$(st 07-q)" = REVIEW ]'
tk 08-c; work 08-c mine clash; p8=$p; tk 09-c; CLOZ_AUTO_REVIEW=0 work 09-c theirs clash
ok "auto review off merges at once" 'merged clash && [ ! -d "$p" ]'
rep 08-c-review DONE; fin 08-c-review
ok "conflict after approval: blocked, worktree kept" '[ -d "$p8" ] && [ "$(git show feat/f:clash.txt)" = theirs ] && grep -q "^STATUS: BLOCKED (policy: merge conflict" <<<"$out" && [ "$(st 08-c)" = BLOCKED ]'
"$S/queue.sh" add "$PWD" review code-review 07-q-review "$CLOZ_DIR/briefs/07-q-review.md" x >/dev/null
o=$(env -u CLOZ_SPAWN_CMD "$S/queue.sh" drain 2>&1) # the real spawn.sh
ok "a queued review passes the ticket gate when drained" 'grep -q "failed 07-q-review.*not inside herdr" <<<"$o"'
ok "queued review that fails to launch: one decision, out of the queue" '[ "$(asked 07-q)" = 1 ] && [ "$(st 07-q)" = HELD ] && [ "$("$S/queue.sh" list)" = "queue empty" ]'

tk 16-r; STUB_RC=4 work 16-r
"$S/queue.sh" add "$PWD" review code-review 16-r-review "$CLOZ_DIR/briefs/16-r-review.md" x >/dev/null
o=$(STUB_RC=1 "$S/queue.sh" drain --auto 2>&1)
ok "auto drain of a review that cannot launch: the one line says a decision was filed" '[ "$o" = "Queue: decision filed for 16-r-review (cloz-decide list)" ] && [ "$(asked 16-r)" = 1 ]'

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
ok "DONE rejected by policy: old approval merges, commits and re-reviews nothing" '! merged 15-j && [ "$(git rev-parse cloz/f/15-j)" = "$s1" ] && [ -n "$(git -C "$p" status --porcelain)" ] && [ "$(n)" = 0 ] && [ "$(st 15-j)" = HELD ]'
rm "$p/key.txt"; rep 15-j DONE; fin 15-j; rep 15-j-review DONE; fin 15-j-review
ok "a later passing DONE is reviewed and merged" 'merged 15-j'
for s in FAIL BLOCKED; do id=16-$s; tk $id; work $id; : > "$SPAWNS"; rep $id $s; fin $id; rep $id-review DONE; fin $id-review
  ok "worker $s: old approval merges nothing" '! merged $id && [ -d "$p" ] && [ "$(n)" = 0 ] && [ "$(st $id)" = $s ]'; done
tk 17-k; work 17-k; : > "$SPAWNS"; rep 17-k FAIL; fin 17-k; rep 17-k-review DONE; printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/17-k-review.md"; fin 17-k-review
rep 17-k-review DONE; fin 17-k-review
ok "a rejected review does not lift the hold" '! merged 17-k'
tk 18-d; work 18-d; again 18-d; rep 18-d FAIL; fin 18-d; : > "$SPAWNS"; touch -d "-5 min" "$CLOZ_DIR/panes/18-d-review"; fin --dead 18-d-review
ok "old review of held work dies: no new review" '[ "$(n)" = 0 ] && ! merged 18-d'

# A review queued once and launched directly later leaves the queue.
tk 19-l; STUB_RC=4 work 19-l
"$S/queue.sh" add "$PWD" review code-review 19-l-review "$CLOZ_DIR/briefs/19-l-review.md" x >/dev/null
rep 19-l DONE; fin 19-l
ok "direct launch removes the queued review" '[ "$("$S/queue.sh" list)" = "queue empty" ]'

# Two finish.sh on one task take turns (the worker's and its review's).
tk 20-m; work 20-m; rep 20-m-review DONE; mkdir -p "$CLOZ_DIR/locks"
exec 7>"$CLOZ_DIR/locks/20-m"; flock 7
timeout 3 "$S/finish.sh" 20-m-review >/dev/null 2>&1 7>&-
ok "finish.sh waits for the other one on the same task" '! merged 20-m'
exec 7>&-; fin 20-m-review
ok "and runs once it is done" 'merged 20-m'
exit $fail
