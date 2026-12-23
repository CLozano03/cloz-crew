#!/usr/bin/env bash
# Tests for cloz-status (scripts/status.sh). Isolated CLOZ_HOME; no herdr needed. Run: tests/status.test.sh
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home; mkdir -p "$CLOZ_HOME"; unset HERDR_ENV; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cd "$T" && git init -q repo && cd repo
. "$S/lib.sh"
I=.scratch/feat/issues; mkdir -p "$I"
tk() { printf '# %s: t\n\n**Blocked by:** %s\n\n**Status:** ready-for-agent\n' "$1" "$2" > "$I/$1-x.md"; }
tk 01 "None (can start immediately)"; tk 02 "01"; tk 03 "01, 02"; tk 04 "None (can start immediately)"

out=$("$S/status.sh" "$I")
ok "nothing done: 0/4, 01+04 ready"        'echo "$out" | grep -q "0/4 listos" && echo "$out" | grep -q "Siguiente: lanzar 01, 04"'
ok "02,03 waiting"                          'echo "$out" | grep -q "2 esperando (02, 03)"'
ok "no 'Necesito' line when nothing needed" '! echo "$out" | grep -q "^Necesito"'
ok "summary is at most 3 lines"             '[ "$(echo "$out" | wc -l)" -le 3 ]'

printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/01-x.md"   # worker id = ticket basename
out=$("$S/status.sh" "$I")
ok "01 done frees 02 (1/4)"                 'echo "$out" | grep -q "1/4 listos" && echo "$out" | grep -q "lanzar 02, 04"'
ok "03 still waits on 02"                   'echo "$out" | grep -q "1 esperando (03)"'

own() { mkdir -p "$CLOZ_DIR/tickets"; realpath "$I/$2"-*.md > "$CLOZ_DIR/tickets/$1"; }   # what cloz-spawn records
mkdir -p "$CLOZ_DIR/panes"; own t02 02; echo p1 > "$CLOZ_DIR/panes/t02"   # worker id = tNN, no report yet, no herdr -> RUNNING
out=$("$S/status.sh" "$I")
ok "tNN worker with pane = en curso"        'echo "$out" | grep -q "1 en curso (02)"'

own 04 04; printf 'STATUS: FAIL\nNOTES: x\n' > "$CLOZ_DIR/inbox/04.md"   # worker id = NN
out=$("$S/status.sh" "$I")
ok "FAIL shows under Necesito de ti"        'echo "$out" | grep -q "^Necesito de ti: .*fallidos 04"'

"$S/queue.sh" add "$root" implement tdd 03 "$I/03-x.md" "QUOTA BLOCK" >/dev/null
out=$("$S/status.sh" "$I")
ok "queued ticket reported"                 'echo "$out" | grep -q "1 en cola (03)"'

"$S/decide.sh" new --from w --title "Pick" --urgency now --opt "A: a" --opt "B: b" >/dev/null
out=$("$S/status.sh" "$I")
ok "open urgent decision counted"           'echo "$out" | grep -q "1 decisión(es) abierta(s) (1 urgente)"'

ok "--json is valid, 4 tickets"             '"$S/status.sh" "$I" --json | jq -e ".total==4 and (.tickets|length)==4 and .open_decisions==1" >/dev/null'
ok "--detail has one line per ticket"       '[ "$("$S/status.sh" "$I" --detail | grep -c "^0[1-4]-x")" = 4 ]'

first=$("$S/status.sh" "$I" --changed); second=$("$S/status.sh" "$I" --changed)
ok "--changed prints once, then silence"    '[ -n "$first" ] && [ -z "$second" ]'
printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/04.md"
ok "--changed speaks again after a change"  '[ -n "$("$S/status.sh" "$I" --changed)" ]'

for n in 02 03; do printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/$n-x.md"; done
rm -f "$CLOZ_HOME"/queue/*.json; "$S/decide.sh" answer "$("$S/decide.sh" list | sed -n '1s/ .*//p')" ok >/dev/null
out=$("$S/status.sh" "$I")
ok "all done -> code-review hint"           'echo "$out" | grep -q "4/4 listos" && echo "$out" | grep -q "Siguiente: todo listo"'

"$S/progress.sh" 02-x EMPIEZO "a"; "$S/progress.sh" 02-x SIGO "step two"
ok "progress appends dated lines"           '[ "$(wc -l < "$CLOZ_DIR/log/02-x.log")" = 2 ] && tail -1 "$CLOZ_DIR/log/02-x.log" | grep -Eq "^[0-9:]{5} SIGO step two$"'
ok "progress rejects a bad state"           '! "$S/progress.sh" 02-x NOPE x 2>/dev/null'
ok "--json shows the last line"            '"$S/status.sh" "$I" --json | jq -e "(.tickets[]|select(.ticket|startswith(\"02\"))|.last)|test(\"SIGO step two\")" >/dev/null'
ok "--detail shows the last line"          'o=$("$S/status.sh" "$I" --detail); echo "$o" | grep -q "SIGO step two"'
ok "no log -> last is null"                 '"$S/status.sh" "$I" --json | jq -e "(.tickets[]|select(.ticket|startswith(\"01\"))|.last)==null" >/dev/null'

# --- six agent states (--json .tickets[].agent_state); ticket states stay as before ---
I0=$I; I=.scratch/g/issues; I2=$I; mkdir -p "$I2"; for n in 11 12 13 14 15 16 17 18 19 20; do tk $n "None (can start immediately)"; done; I=$I0
for n in 11 12 13; do echo p > "$CLOZ_DIR/panes/$n-x"; done
"$S/decide.sh" new --from 12-x --title "Q" --opt "A: a" --opt "B: b" >/dev/null
jq -cn '{ts:"2030-01-01T00:00:00+00:00",from:"13-x",to:"other",kind:"send",reason:"ping",ref:"",status:"pending"}' >> "$CLOZ_DIR/messages.jsonl"
printf 'STATUS: BLOCKED\n' > "$CLOZ_DIR/inbox/14-x.md"; printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/15-x.md"
mkdir -p "$CLOZ_DIR/agents"; echo implement-16-x > "$CLOZ_DIR/agents/16-x"   # spawned, but no pane and no report
echo p > "$CLOZ_DIR/panes/18-x"; jq -cn '{ts:"2030-01-01T00:00:00+00:00",from:"18-x",to:"human",kind:"send",reason:"need you",ref:"",status:"pending"}' >> "$CLOZ_DIR/messages.jsonl"
echo p > "$CLOZ_DIR/panes/19-x"; printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/19-x.md"; printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/19-x-review.md"
echo p > "$CLOZ_DIR/panes/20-x"; touch -d '2000-01-01' "$CLOZ_DIR/panes/20-x"
js=$("$S/status.sh" "$I2" --json)
mkdir -p "$T/bin"; printf '#!/bin/sh\nexit 1\n' > "$T/bin/herdr"; chmod +x "$T/bin/herdr"   # mocked herdr: knows no agent
jd=$(PATH="$T/bin:$PATH" HERDR_ENV=1 CLOZ_DEAD_GRACE=0 "$S/status.sh" "$I2" --json)
as() { echo "$js" | jq -e --arg n "$1" --arg s "$2" '.tickets[]|select(.ticket|startswith($n))|.agent_state==$s' >/dev/null; }
ok "pane, nothing pending -> trabajando"       'as 11 trabajando'
ok "open decision -> esperando-humano"         'as 12 esperando-humano'
ok "pending message to an agent -> esperando-agente" 'as 13 esperando-agente'
ok "BLOCKED report -> bloqueado"               'as 14 bloqueado'
ok "DONE report -> listo-para-revisar"         'as 15 listo-para-revisar'
ok "no pane, no report -> muerto"              'as 16 muerto'
ok "pending message to human -> esperando-humano" 'as 18 esperando-humano'
ok "DONE with DONE review -> not listo-para-revisar" '! as 19 listo-para-revisar'
ok "dead pane (mocked herdr) -> muerto"        'echo "$jd" | jq -e ".tickets[]|select(.ticket|startswith(\"20\"))|.agent_state==\"muerto\"" >/dev/null'
ok "never spawned -> agent_state null"         'echo "$js" | jq -e ".tickets[]|select(.ticket|startswith(\"17\"))|.agent_state==null" >/dev/null'
ok "ticket states unchanged (16 still READY)"  'echo "$js" | jq -e ".tickets[]|select(.ticket|startswith(\"16\"))|.state==\"READY\"" >/dev/null'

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
