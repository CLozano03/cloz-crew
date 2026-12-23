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
# flow-gates/32. A ticket whose own name ends in -review is a ticket: what it was launched with tells, not the slug.
launched() { mkdir -p "$CLOZ_DIR/tickets"; echo "$I/$1.md" > "$CLOZ_DIR/tickets/$1"; } # what spawn.sh records
tk 21-merge-after-review; tk 22-dep 21; : > "$SPAWNS"; launched 21-merge-after-review; work 21-merge-after-review
ok "a ticket named -review gets an auto-review and is not merged before it" '! merged 21-merge-after-review && [ -f "$CLOZ_DIR/panes/21-merge-after-review-review" ] && [ "$(n)" = 1 ] && [ "$(st 21-merge-after-review)" = REVIEW ] && [ "$(st 22-dep)" = WAITING ]'
: > "$SPAWNS"; rep 21-merge-after-review-review DONE; fin 21-merge-after-review-review
ok "its review is not reviewed, and merges it" 'merged 21-merge-after-review && [ "$(n)" = 0 ] && [ "$(st 22-dep)" = READY ]'
for s in FAIL BLOCKED; do id=23-$s-review; tk $id; launched $id; rep $id $s; fin $id
  ok "ticket -review $s: a notice" 'grep -q "^NOTIFY" <<<"$out"'; done
tk 24-x-review; work 24-x-review; : > "$SPAWNS"; rep 24-x-review-review FAIL; fin 24-x-review-review
ok "failed review of a -review ticket: one decision on it" '! merged 24-x-review && [ "$(asked 24-x-review)" = 1 ] && [ "$(n)" = 0 ]'
tk 25-y-review; work 25-y-review; touch -d "-5 min" "$CLOZ_DIR/panes/25-y-review-review"; fin --dead 25-y-review-review
ok "dead review of a -review ticket: one decision" '[ "$(asked 25-y-review)" = 1 ] && [ "$(st 25-y-review)" = HELD ]'
tk 26-z-review; p=$("$S/wt.sh" new f 26-z-review); echo z > "$p/26-z-review.txt"; rep 26-z-review DONE; CLOZ_SPAWN_CMD=true fin 26-z-review
: > "$SPAWNS"; "$S/finish.sh" --orphans >/dev/null 2>&1
ok "a -review ticket with no reviewer gets one again" 'grep -q "26-z-review-review" "$SPAWNS"'
printf '21-merge-after\tSCRUM-1\n' > "$CLOZ_DIR/jira.tsv"; printf '#!/bin/sh\n' > "$T/bin/jira"; chmod +x "$T/bin/jira"
ok "jira: a -review ticket is not its prefix; a review is its ticket" '[ -z "$(CLOZ_JIRA_PROJECT=S "$S/jira.sh" key 21-merge-after-review)" ] && printf "21-merge-after-review\tSCRUM-2\n" >> "$CLOZ_DIR/jira.tsv" && [ "$(CLOZ_JIRA_PROJECT=S "$S/jira.sh" key 21-merge-after-review-review)" = SCRUM-2 ]'
rm "$T/bin/jira"
# A review launched by hand on the ticket file has no brief from finish.sh: still a review.
tk 27-h; echo "$I/27-h.md" > "$CLOZ_DIR/tickets/27-h-review"; : > "$SPAWNS"; rep 27-h-review DONE; fin 27-h-review
ok "a review launched by hand is not reviewed" '[ "$(n)" = 0 ]'
# Fix or accept a failed review (flow-gates/03).
mkdir -p "$I/.." "$CLOZ_DIR/meta" "$CLOZ_DIR/tickets"; : > "$I/../spec.md"; printf 'spec\ntickets\n' > "$I/../.approved"
fixable() { echo '{"profile":"implement","skill":"cloz-implement"}' > "$CLOZ_DIR/meta/$1.json"; }
F=$PWD/.scratch/g/issues; mkdir -p "$F"; : > "$F/../spec.md"; printf 'spec\ntickets\n' > "$F/../.approved"; I0=$I; I=$F
tk 01-w; tk 02-v 01; fixable 01-w
gwork() { p=$("$S/wt.sh" new g "$1"); echo "$1" > "$p/$1.txt"; rep "$1" DONE; fin "$1"; }
in_g() { git cat-file -e "feat/g:$1.txt" 2>/dev/null; }
dec() { basename "$(grep -l "^from: $1-review" "$CLOZ_HOME"/decisions/*.md | head -1)" .md; }
ans() { out=$("$S/decide.sh" answer "$(dec "$1")" "$2" 2>&1); }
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
tk 15-kill; : > "$SPAWNS"; printf '#!/bin/sh\nkill -9 $PPID\n' > "$T/killer"; chmod +x "$T/killer"
p=$("$S/wt.sh" new g 15-kill); echo k > "$p/k.txt"; rep 15-kill DONE; CLOZ_SPAWN_CMD=$T/killer fin 15-kill
ok "finish.sh killed before the reviewer: nothing runs" '[ "$(st 15-kill)" = REVIEW ] && [ ! -f "$CLOZ_DIR/panes/15-kill-review" ]'
"$S/finish.sh" --orphans >/dev/null 2>&1
ok "and the review is launched again" 'grep -q "15-kill-review" "$SPAWNS" && [ -f "$CLOZ_DIR/panes/15-kill-review" ]'
: > "$SPAWNS"; "$S/finish.sh" --orphans >/dev/null 2>&1
ok "only once, and never for one already asked about" '[ "$(n)" = 0 ]'
tk 16-die; gwork 16-die; echo p > "$CLOZ_DIR/panes/16-die"; rep 16-die-review DONE; fin 16-die-review
rm "$CLOZ_DIR/inbox/16-die.md"; touch -d '-5 min' "$CLOZ_DIR/panes/16-die"; fin --dead 16-die; : > "$SPAWNS"; "$S/finish.sh" --orphans >/dev/null 2>&1
ok "worker dies after its review ended: review launched again" 'grep -q "16-die-review" "$SPAWNS" && ! in_g 16-die'

tk 17-rm; STUB_RC=4 gwork 17-rm; "$S/queue.sh" add "$PWD" review code-review 17-rm-review "$CLOZ_DIR/briefs/17-rm-review.md" x >/dev/null
q=$(ls "$CLOZ_HOME"/queue/*-17-rm-review.json); jq '.t=0' "$q" > "$q.n" && mv "$q.n" "$q"; "$S/queue.sh" drain >/dev/null 2>&1
"$S/decide.sh" answer "$(jq -r .age_dec "$q")" remove >/dev/null; "$S/queue.sh" drain >/dev/null 2>&1
ok "removing a queued review files a decision" '[ ! -f "$q" ] && [ "$(asked 17-rm)" = 1 ] && [ "$(st 17-rm)" = HELD ]'

tk 18-lock; STUB_RC=4 gwork 18-lock; printf '#!/bin/sh\nsleep 3\n' > "$T/slow"; chmod +x "$T/slow"; rep 18-lock DONE
CLOZ_SPAWN_CMD=$T/slow "$S/finish.sh" 18-lock >/dev/null 2>&1 & sleep 2
ok "the task lock is held while finish.sh runs" '! flock -n "$CLOZ_DIR/locks/18-lock" true && [ "$(pgrep -P $! -fc "finish.sh 18-lock")" = 0 ]'
wait

# flow-gates/30. A failed review, its automatic fix ("$fx") under way:
failed() { tk "$1"; fixable "$1"; gwork "$1"; rep "$1-review" FAIL; fin "$1-review"; fx=$(ls "$F" | grep "fix-${1#*-}\.md"); fx=${fx%.md}; }
failed 30-gone; gwork "$fx"; "$S/wt.sh" drop 30-gone --force >/dev/null; rep "$fx-review" DONE; fin "$fx-review"
ok "discarded work is not merged through its approved fix: one decision" '! in_g 30-gone && ! in_g "$fx" && [ "$(asked "$fx")" = 1 ]'
failed 40-noar; p=$("$S/wt.sh" new g "$fx"); "$S/wt.sh" drop 40-noar --force >/dev/null; CLOZ_AUTO_REVIEW=0 gwork "$fx"
ok "nor by a fix that finishes with auto review off" '! in_g 40-noar && ! in_g "$fx"'
tk 50-rej; gwork 50-rej; rep 50-rej-review FAIL; fin 50-rej-review; echo again > "$p/again.txt"; rep 50-rej DONE; CLOZ_AUTO_REVIEW=0 fin 50-rej
ok "a rejected ticket relaunched with auto review off is not merged unreviewed" '! in_g 50-rej && ! in_g again'

tk 60-own; p=$("$S/wt.sh" new g 60-own); echo o > "$p/o.txt"; rep 60-own DONE; CLOZ_SPAWN_CMD=$T/killer fin 60-own
mkdir -p "$CLOZ_DIR/orchs"; echo theirs > "$CLOZ_DIR/orchs/60-own"; : > "$SPAWNS"; HERDR_PANE_ID=mine "$S/finish.sh" --orphans >/dev/null 2>&1
ok "--orphans leaves another orchestrator's ticket alone" '! grep -q 60-own-review "$SPAWNS"'
HERDR_PANE_ID=theirs "$S/finish.sh" --orphans >/dev/null 2>&1
ok "and its own orchestrator relaunches it" 'grep -q 60-own-review "$SPAWNS"'

STUB_RC=4 failed 70-qfix
"$S/queue.sh" add "$PWD" implement cloz-implement "$fx" "$F/$fx.md" x >/dev/null
q=$(ls "$CLOZ_HOME"/queue/*-"$fx".json); jq '.t=0' "$q" > "$q.n" && mv "$q.n" "$q"; "$S/queue.sh" drain >/dev/null 2>&1
"$S/decide.sh" answer "$(jq -r .age_dec "$q")" remove >/dev/null; "$S/queue.sh" drain >/dev/null 2>&1
ok "removing a queued fix files one decision on the ticket" '[ ! -f "$q" ] && [ "$(asked 70-qfix)" = 1 ]'
ans 70-qfix accept
ok "which can be accepted" 'in_g 70-qfix'
failed 80-a-review
ok "flow-gates/32: a failed review of a -review ticket gets the automatic fix" '! in_g 80-a-review && [ -f "$F/$fx.md" ] && [ "$(asked 80-a-review)" = 0 ]'
I=$I0
exit $fail
