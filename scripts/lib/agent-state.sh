# Pure (no git needed): the ONE derivation of the six agent states. Sourced by lib.sh, status.sh and agent-state.sh (-> cloz-web).
. "$(dirname "${BASH_SOURCE[0]}")/names.sh"
# worker_gone <id> -> exit 0 only when the worker is really gone: herdr does not know its agent (looked up by the DERIVED name, so
# callers holding the raw task-id cannot misjudge it) AND its pane record is older than the start grace. cloz-spawn writes
# panes/<id> BEFORE the agent exists; without the grace a live worker was declared dead and its pane
# closed (incident 2026-12-10, 03-decide-escalation-log). Before the agent exists spawn waits for the pane at most grace - 30 s
# (60 s), then touches panes/<id> again, so `agent start` gets the whole grace (the whole spawn can take more than 90 s).
# CLOZ_DEAD_GRACE seconds, default 90.
worker_gone() {
  local f="$CLOZ_DIR/panes/$1"
  herdr agent get "$(agent_name "$1")" >/dev/null 2>&1 && return 1
  [ -f "$f" ] && [ $(( $(date +%s) - $(stat -c %Y "$f") )) -lt "${CLOZ_DEAD_GRACE:-90}" ] && return 1
  return 0; }

# owns <short-id> <ticket-file> [<report>] -> true when cloz-spawn recorded that ticket for the id and the report (if given) is not
# older than that spawn. Short ids (NN, tNN) are reused across features; without this proof their traces are ignored.
owns() {
  local r="$CLOZ_DIR/tickets/$1"
  [ "$(cat "$r" 2>/dev/null)" = "$(realpath "$2")" ] && { [ -z "${3:-}" ] || [ ! "$3" -ot "$r" ]; }; }

# agent_state <id> [<NN> <ticket-file>] -> one of trabajando esperando-humano esperando-agente bloqueado listo-para-revisar muerto, or "" when
# no agent was ever spawned for the ticket (no report, pane or agents/ record). Order: report > pane liveness > open decision > pending message.
agent_state() { # needs CLOZ_DIR and $dec (output of `decide.sh list --no-sweep`, or "none")
  local id st="" a r short ids=("$1") MSGS="$CLOZ_DIR/messages.jsonl"
  [ -n "${2:-}" ] && ids+=("$2" "t$2")
  for id in "${ids[@]}"; do
    short=; [ "$id" = "$1" ] || { short=1; owns "$id" "$3" || continue; }
    if [ -s "$CLOZ_DIR/inbox/$id.md" ] && { [ -z "$short" ] || owns "$id" "$3" "$CLOZ_DIR/inbox/$id.md"; }; then
      st=$(sed -n 's/^STATUS: *\([A-Z]*\).*/\1/p' "$CLOZ_DIR/inbox/$id.md" | head -1)
      r="$CLOZ_DIR/inbox/$id-review.md"; [ -z "$short" ] || owns "$id" "$3" "$r" || r=/dev/null
      if [ "$st" = DONE ] && [ "$(sed -n 's/^STATUS: *\([A-Z]*\).*/\1/p' "$r" 2>/dev/null | head -1)" = DONE ]; then continue; fi # reviewed: nothing left to review
      case $st in DONE) echo listo-para-revisar;; FAIL|BLOCKED) echo bloqueado;; *) echo trabajando;; esac; return; fi
    if [ -f "$CLOZ_DIR/panes/$id" ]; then
      if command -v herdr >/dev/null 2>&1 && [ "${HERDR_ENV:-}" = 1 ] && worker_gone "$id"; then echo muerto; return; fi
      a=$(agent_name "$id")
      if echo "$dec" | grep -Eq "\] ($id|$a): "; then echo esperando-humano; return; fi
      if [ -s "$MSGS" ] && jq -rs --arg a "$a" --arg i "$id" '[.[]|select((.from==$a or .from==$i) and .to=="human" and .status=="pending")]|length' "$MSGS" | grep -qv '^0$'; then
        echo esperando-humano; return; fi
      if [ -s "$MSGS" ] && jq -rs --arg a "$a" --arg i "$id" '[.[]|select((.from==$a or .from==$i) and .to!="human" and .status=="pending")]|length' "$MSGS" | grep -qv '^0$'; then
        echo esperando-agente; return; fi
      echo trabajando; return; fi
    [ -e "$CLOZ_DIR/agents/$id" ] && { echo muerto; return; }
  done; }

