#!/usr/bin/env bash
# Tests for cloz-status: short ids of other features, and failed reviews that hold a DONE ticket. Isolated CLOZ_HOME. Run: tests/status-held.test.sh
. "$(dirname "$0")/status.setup.sh"
mkdir -p "$CLOZ_DIR/inbox" "$CLOZ_DIR/panes" "$CLOZ_DIR/agents" "$CLOZ_DIR/tickets" .scratch/feat/issues; : > .scratch/feat/issues/02-x.md # another feature's ticket
# --- short ids left over from another feature never count for a new ticket
I=.scratch/new/issues; mkdir -p "$I"; for n in 01 02 03 04; do tk $n "None (can start immediately)"; done; tk 05 "01"; for f in "$I"/*-x.md; do mv "$f" "${f%-x.md}-y.md"; done
printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/01.md"                       # no record at all
printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/t02.md"; echo "$T/repo/.scratch/feat/issues/02-x.md" > "$CLOZ_DIR/tickets/t02"   # another feature's
echo p > "$CLOZ_DIR/panes/03"; echo a > "$CLOZ_DIR/agents/t03"
"$S/queue.sh" add "$root" implement tdd 04 .scratch/feat/issues/04-x.md q >/dev/null
js=$("$S/status.sh" "$I" --json)
ok "foreign short ids: READY/WAITING, no agent_state, no worker" 'echo "$js" | jq -e ".done==0 and ([.tickets[].state]==[\"READY\",\"READY\",\"READY\",\"READY\",\"WAITING\"]) and all(.tickets[]; .agent_state==null and .worker==null)" >/dev/null'
ok "foreign short ids: summary"             '"$S/status.sh" "$I" | grep -q "0/5 listos"'
ok "foreign short ids: --detail"            '! "$S/status.sh" "$I" --detail | grep -q DONE'
ok "old reports are left in place"          '[ -s "$CLOZ_DIR/inbox/01.md" ] && [ -s "$CLOZ_DIR/inbox/t02.md" ]'
own 01 01; touch -d '2000-01-01' "$CLOZ_DIR/inbox/01.md"                   # respawned here, old report still lying around
echo p > "$CLOZ_DIR/panes/01"
ok "report older than the spawn is ignored" '"$S/status.sh" "$I" --json | jq -e ".tickets[0]|.state==\"RUNNING\" and .agent_state==\"trabajando\"" >/dev/null'
printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/01.md"; printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/01-review.md"; touch -d '2000-01-01' "$CLOZ_DIR/inbox/01-review.md"
ok "own short id counts; foreign review does not" '"$S/status.sh" "$I" --json | jq -e ".tickets[0]|.state==\"DONE\" and .agent_state==\"listo-para-revisar\" and .worker==\"01\"" >/dev/null'
rm -f "$CLOZ_HOME"/queue/*.json; "$S/queue.sh" add "$root" implement tdd 04 "$I/04-y.md" q >/dev/null
ok "own short id queued counts"             '"$S/status.sh" "$I" --json | jq -e ".tickets[3].state==\"QUEUED\"" >/dev/null'

ok "no issues dir -> exit 2"                '"$S/status.sh" "$T/nope" 2>/dev/null; [ $? = 2 ]'

# --- short id from before tickets/<id> existed: wt/<id>.env proves the feature
I=.scratch/old/issues; mkdir -p "$I" "$CLOZ_DIR/wt"; for n in 31 32 33 34; do tk $n "None (can start immediately)"; done
for n in 31 32 33; do echo p > "$CLOZ_DIR/panes/t$n"; done
echo feature=old > "$CLOZ_DIR/wt/t31.env"; echo feature=other > "$CLOZ_DIR/wt/t32.env"
echo feature=old > "$CLOZ_DIR/wt/t34.env"; printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/t34.md"
out=$("$S/status.sh" "$I")
ok "wt env of this feature proves a short id"  'echo "$out" | grep -q "1 en curso (31)" && echo "$out" | grep -q "1/4 listos"'
ok "no proof or other feature: ignored"        'echo "$out" | grep -q "lanzar 32, 33"'
ok "agent_state uses the same proof"           '"$S/status.sh" "$I" --json | jq -e "(.tickets[]|select(.ticket|startswith(\"31\"))|.agent_state)==\"trabajando\"" >/dev/null'
git -c user.name=t -c user.email=t@t commit -q --allow-empty -m i; "$S/wt.sh" new old t33 >/dev/null; rm "$CLOZ_DIR/tickets/t33" 2>/dev/null
printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/t33.md"; "$S/wt.sh" drop t33 >/dev/null
ok "proof survives the worktree drop"          '"$S/status.sh" "$I" | grep -q "2/4 listos"'
# --- a failed review holds a DONE ticket ---
I=.scratch/r/issues; mkdir -p "$I"
tk 31 "None (can start immediately)"; tk 32 "31"
rep() { printf 'STATUS: %s\n' "$2" > "$CLOZ_DIR/inbox/$1.md"; }
st() { "$S/status.sh" "$I" --json | jq -r ".tickets[]|select(.ticket==\"$1\")|.state"; }
ask() { "$S/decide.sh" new --from "$1-review" --title "Review of $1 reported FAIL" --ctx "Review report: $CLOZ_DIR/inbox/$1-review.md" --opt "A: a" --opt "B: b"; }
reply() { "$S/decide.sh" answer "$1" accept >/dev/null; }
rep 31-x DONE
ok "DONE without review report counts"      '[ "$(st 31-x)" = DONE ] && [ "$(st 32-x)" = READY ]'
rep 31-x-review FAIL
out=$("$S/status.sh" "$I")
ok "failed review: not counted, dependent waits" '[[ $out == *"0/2 listos"* && $out == *"1 con review fallida (31)"* && $out == *"1 esperando (32)"* ]]'
ok "failed review: needs the human, not finished" '[[ $out == *"Necesito de ti: "*"review fallida 31"* && $out != *"todo listo"* ]]'
ok "failed review: --json state and reason"  '[ "$(st 32-x)" = WAITING ] && "$S/status.sh" "$I" --json | jq -e ".done==0 and .tickets[0].state==\"HELD\" and .tickets[0].held==\"review FAIL\"" >/dev/null'
ok "failed review: --detail"                 'o=$("$S/status.sh" "$I" --detail); echo "$o" | grep -Eq "^31-x +HELD .*review FAIL" && echo "$o" | grep -Eq "^32-x +WAITING"'
rep 31-x-review BLOCKED
ok "BLOCKED review holds too"                '[ "$(st 31-x)" = HELD ]'
rep 31-x-review FAIL

d=$(ask 31-x); sed -i 's/^status: open/status: unanswered/' "$CLOZ_HOME/decisions/$d.md"; mv "$CLOZ_HOME/decisions/$d.md" "$CLOZ_HOME/decisions/done/"
ok "archived unanswered decision: still held" '[ "$(st 31-x)" = HELD ]'
d=$(ask 31-x); sed -i 's/^---$/stale: yes\n---/' "$CLOZ_HOME/decisions/$d.md"
ok "stale open decision: still held"         '[ "$(st 31-x)" = HELD ]'
reply "$d"
ok "answered decision: done again"           '[ "$(st 31-x)" = DONE ] && [ "$(st 32-x)" = READY ]'
A=$(ls -t "$CLOZ_HOME"/decisions/done/*.md | xargs grep -l '^answered_by: ' | head -1); cp -p "$A" "$T/answer.bak"
for a in obsolete arreglar "A: fix it" "no, fix it first" "fix: respawn a worker on the findings" fix "drop: abandon the ticket" drop; do
  sed -i "s/^answer: .*/answer: $a/" "$A"; ok "answered \"$a\": still held" '[ "$(st 31-x)" = HELD ]'; done
for a in accept "accept: ship as is" Accept; do sed -i "s/^answer: .*/answer: $a/" "$A"; ok "answered \"$a\": released" '[ "$(st 31-x)" = DONE ]'; done
cp -p "$T/answer.bak" "$A"
touch -d "+1 minute" "$CLOZ_DIR/inbox/31-x-review.md"
ok "a newer failed review needs a new answer" '[ "$(st 31-x)" = HELD ]'
touch "$CLOZ_DIR/inbox/31-x-review.md"; rm "$CLOZ_HOME"/decisions/done/*31-x-review*

printf '# 33: fix\n\nFix-of: %s\n**Blocked by:** None\n' "$(realpath "$I/31-x.md")" > "$I/33-fix-x.md"
echo p > "$CLOZ_DIR/panes/33-fix-x"
out=$("$S/status.sh" "$I")
ok "fix running: wait for it, nothing needed" '[[ $out == *"Siguiente: esperar 33"* && $out != *"Necesito"*"review fallida"* ]]'
rm "$CLOZ_DIR/panes/33-fix-x"; rep 33-fix-x DONE; echo p > "$CLOZ_DIR/panes/33-fix-x-review"
out=$("$S/status.sh" "$I")
ok "fix under review: wait for it"           '[[ $out == *"Siguiente: esperar review de 33"* && $out != *"Necesito"*"review fallida"* ]]'
rm "$CLOZ_DIR/panes/33-fix-x-review"
ok "fix DONE without review: still held"     '[ "$(st 31-x)" = HELD ]'
rep 33-fix-x-review FAIL
out=$("$S/status.sh" "$I")
ok "fix review failed: both held"            '[ "$(st 31-x)" = HELD ] && [ "$(st 33-fix-x)" = HELD ] && [[ $out != *"todo listo"* ]]'
printf '# 35: fix\n\nFix-of: %s\n**Blocked by:** None\n' "$(realpath "$I/33-fix-x.md")" > "$I/35-fix-fix-x.md"; echo p > "$CLOZ_DIR/panes/35-fix-fix-x"
out=$("$S/status.sh" "$I")
ok "fix of a fix running: nothing needed"    '[[ $out == *"Siguiente: esperar 35"* && $out != *"Necesito"*"review fallida"* ]]'
rm "$CLOZ_DIR/panes/35-fix-fix-x"; rep 35-fix-fix-x DONE; rep 35-fix-fix-x-review DONE
ok "fix of a fix reviewed: whole chain done" '[ "$(st 31-x)" = DONE ] && [ "$(st 33-fix-x)" = DONE ]'
rm "$I/35-fix-fix-x.md"
reply "$(ask 33-fix-x)"
ok "answering the fix decision frees both"   '[ "$(st 31-x)" = DONE ] && [ "$(st 33-fix-x)" = DONE ]'
rm "$CLOZ_HOME"/decisions/done/*33-fix-x-review*; rep 33-fix-x-review DONE
ok "fix DONE with DONE review: done again"   '[ "$(st 31-x)" = DONE ] && [ "$(st 32-x)" = READY ]'

tk 34 "None (can start immediately)"; rep 34-review FAIL; touch -d "-1 hour" "$CLOZ_DIR/inbox/34-review.md"; own 34 34; rep 34 DONE
ok "older review of a reused short id is ignored" '[ "$(st 34-x)" = DONE ]'
rep 34-review FAIL
ok "own review of a short id holds"          '[ "$(st 34-x)" = HELD ]'
exit $fail
