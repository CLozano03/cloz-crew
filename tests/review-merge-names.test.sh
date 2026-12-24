#!/usr/bin/env bash
# Review before merge: queued and concurrent reviews, and tickets named -review (flow-gates/32). Run: tests/review-merge-names.test.sh
. "$(dirname "$0")/review-merge.setup.sh"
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
exit $fail
