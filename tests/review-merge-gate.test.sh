#!/usr/bin/env bash
# Review before merge (flow-gates/02): a DONE stays on its branch until the review of that exact commit says DONE. Real commands, temp repo and state, stubbed spawn, no herdr. Run: tests/review-merge-gate.test.sh
. "$(dirname "$0")/review-merge.setup.sh"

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

exit $fail
