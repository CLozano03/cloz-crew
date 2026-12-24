#!/usr/bin/env bash
# Dead workers, queued reviews and fixes, discarded work (flow-gates/30). Run: tests/review-merge-orphans.test.sh
. "$(dirname "$0")/review-merge.setup.sh"
feature_g
printf '#!/bin/sh\nkill -9 $PPID\n' > "$T/killer"; chmod +x "$T/killer"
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
exit $fail
