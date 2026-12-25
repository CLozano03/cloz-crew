#!/usr/bin/env bash
# The graph engine: events, Jira sends and usage rows are not repeated (graph-engine/06). Run: tests/finish-graph-sends.test.sh
. "$(dirname "$0")/finish-graph.setup.sh"
# graph-engine/06: events, Jira and usage rows. One finish is killed and run again; every send must end up there once.
# $1 = direct | approved | rejected | dead: leaves the ticket one finish short of its end, that finish's arguments in $last
sending() {
  W=$T/send-$1-$2; fixture "$([ $1 = direct ] && echo tidy || echo implement)"
  echo "{\"id\":\"01-w\",\"profile\":\"$([ $1 = direct ] && echo tidy || echo implement)\",\"skill\":\"cloz-implement\"}" > "$CLOZ_DIR/meta/01-w.json"
  export CLOZ_JIRA_PROJECT=P CLOZ_EVENTS=$W/events CLOZ_USAGE_LOG=$W/usage CLOZ_AUTO_FIX=0
  printf '#!/bin/sh\necho "$*" >> "%s/jira.log"\n' "$W" > "$W/bin/jira"; chmod +x "$W/bin/jira"; printf '01-w\tP-1\n' > "$CLOZ_DIR/jira.tsv"
  last=(01-w)
  case $1 in
    approved|rejected) "$R/scripts/finish.sh" 01-w >/dev/null 2>&1; echo '{"id":"01-w-review","profile":"review"}' > "$CLOZ_DIR/meta/01-w-review.json"
      report 01-w-review "$([ $1 = approved ] && echo DONE || echo FAIL)"; last=(01-w-review) ;;
    dead) mkdir -p "$CLOZ_DIR/panes"; echo p > "$CLOZ_DIR/panes/01-w"; touch -d '1 hour ago' "$CLOZ_DIR/panes/01-w"; last=(--dead 01-w) ;;
  esac
}
# one line per thing sent; decision ids differ from run to run
sends() { { jq -r '"event \(.type) \(if .type == "decision.opened" then .worker else .id end) \(.status // "")"' "$W/events"
  ls "$W/home/decisions" 2>/dev/null | grep '\.md$' | sed 's/.*/decision/'
  sed 's/^/jira /' "$W/jira.log"; jq -r '"usage \(.id)"' "$W/usage"; } 2>/dev/null | sort; }
resend() (
  sending $1 $2
  { CRASH_AT=$2 NODE_OPTIONS=--import=$R/tests/graph-crash.mjs "$R/scripts/finish.sh" "${last[@]}" >/dev/null 2>&1; rc=$?; } 2>/dev/null
  # --dead is only asked for a worker that still has its pane record (crew-inbox)
  [ $rc = 137 ] && { [ $1 != dead ] || [ -f "$CLOZ_DIR/panes/01-w" ]; } && "$R/scripts/finish.sh" "${last[@]}" >/dev/null 2>&1
  [ "$2" = 0 ] && sends > "$T/want-$1"
  diff <(sends) "$T/want-$1" >/dev/null || echo "$1: killed at $2: $(diff <(sends) "$T/want-$1" | grep '^[<>]' | tr '\n' ' ')" >> "$T/resent"
  [ $rc != 137 ]
)
for kase in direct approved rejected dead; do
  [ $kase = dead ] && MIN=1 # it does fewer than 16 things
  resend $kase 0
  ok "$kase: killed at every operation, each event, Jira send and usage row is there once" '[ -s "$T/want-$kase" ] && sweep resend $kase && ! grep "^$kase:" "$T/resent" 2>/dev/null'
done
unset MIN
# The gap: a kill after a send and before it is noted down sends it again. $1 = the send to die on: its command and a word of it.
# The fake command does the send, then kills the script that runs it and finish. Prints what ended up there twice.
gap() (
  sending direct gap-$1; real=$(command -v $1)
  printf '#!/bin/bash\n%s "$@"; rc=$?\nif [[ " $* " == *"%s"* && ! -e %s/cut ]]; then touch %s/cut; kill -9 $(ps -o ppid= $PPID) $PPID; fi\nexit $rc\n' \
    "$([ $1 = jira ] && echo "$W/bin/jira.sent" || echo "$real")" "$2" "$W" "$W" > "$W/bin/$1.cut"
  [ $1 = jira ] && mv "$W/bin/jira" "$W/bin/jira.sent"; mv "$W/bin/$1.cut" "$W/bin/$1"; chmod +x "$W/bin/$1"; hash -r
  { "$R/scripts/finish.sh" 01-w >/dev/null 2>&1; } 2>/dev/null
  "$R/scripts/finish.sh" 01-w >/dev/null 2>&1
  sends | uniq -c | awk '$1 > 1' | tr -s ' '
)
ok "gap: a kill between an event and its note repeats that event, once, and nothing else" '[ "$(gap jq worker.completed)" = " 2 event worker.completed 01-w DONE" ]'
ok "gap: a kill between a Jira send and its note repeats that send, once, and nothing else" '[ "$(gap jira move)" = " 2 jira issue move P-1 In Review --comment cloz: worker DONE" ]'
jira_down() (
  sending direct down; printf '#!/bin/sh\nexit 1\n' > "$W/bin/jira"
  "$R/scripts/finish.sh" 01-w >/dev/null 2>&1 && merged && [ -f "$CLOZ_DIR/done/01-w" ]
)
ok "Jira failing does not stop the ticket" jira_down
exit $fail
