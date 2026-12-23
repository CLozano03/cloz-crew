#!/usr/bin/env bash
# usage-log.sh snap | start <id> <profile> <skill> <kind> | record <id> | report [N]
# Builds a dataset of what each worker costs, to learn how a subscription is spent.
# - start:  snapshot of the subscription windows (5h/7d %) when the worker is spawned  -> $CLOZ_DIR/meta/<id>.json
# - record: on report, snapshot again + the worker's own token usage from its pi session -> ~/.local/state/cloz/usage.jsonl
# Window % comes from clozpi's usage.json (Anthropic headers, ~1% resolution, shared by EVERYTHING on the account),
# so one worker's delta is noisy; tokens are exact per worker. Over many rows, tokens vs. %-delta calibrates LIMIT.
set -euo pipefail
LOG="${CLOZ_USAGE_LOG:-$HOME/.local/state/cloz/usage.jsonl}"
PI_DIR="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"
snap() { # {"at":ms,"p5h":n,"p7d":n,"age_s":n}; nulls if unknown
  jq -c --argjson now "$(date +%s%3N)" '{p5h:(.windows[]?|select(.label|test("hour"))|.percent), p7d:(.windows[]?|select(.label|test("day"))|.percent), age_s:(($now-.at)/1000|floor)}' \
    "$PI_DIR/usage.json" 2>/dev/null || echo '{"p5h":null,"p7d":null,"age_s":null}'; }
cmd=${1:-report}; shift || true
case "$cmd" in
  snap) snap ;;
  start) . "$(dirname "$(readlink -f "$0")")/lib.sh"; id=$1 profile=$2 skill=$3 kind=$4
    mkdir -p "$CLOZ_DIR/meta"
    jq -cn --arg id "$id" --arg profile "$profile" --arg skill "$skill" --arg kind "$kind" --argjson t "$(date +%s)" --argjson s "$(snap)" \
      '{id:$id,profile:$profile,skill:$skill,kind:$kind,started:$t,start:$s}' > "$CLOZ_DIR/meta/$id.json" ;;
  record) . "$(dirname "$(readlink -f "$0")")/lib.sh"; id=$1; m="$CLOZ_DIR/meta/$id.json"
    [ -f "$m" ] || exit 0
    grep -q "\"id\":\"$id\".*\"end\"" "$LOG" 2>/dev/null && exit 0 # already recorded
    tok='{"calls":null,"input":null,"output":null,"cache_read":null,"cache_write":null,"cost_usd":null,"model":null}'
    if [ "$(jq -r .kind "$m")" = pi ]; then
      # the worker session = the one whose FIRST user message is the expanded skill prompt and mentions its inbox file (not the orchestrator's).
      # An id can be launched again: newest first (pi names a session by its start time), and only this state dir's (as lib/session.mts).
      for f in $(grep -rl "inbox/$id.md" "$PI_DIR/sessions" 2>/dev/null | awk -F/ '{print $NF"/"$0}' | sort -r | cut -d/ -f2-); do
        first=$(jq -rs '[.[]|select(.message.role=="user")][0]|.message.content|if type=="array" then map(.text//"")|join("") else . end' "$f" 2>/dev/null)
        case "$first" in "<skill"*"$CLOZ_DIR/inbox/$id.md"*)
          tok=$(jq -s -c '[.[]|select(.message.role=="assistant" and .message.usage)] as $a
            | {calls:($a|length), input:($a|map(.message.usage.input//0)|add), output:($a|map(.message.usage.output//0)|add),
               cache_read:($a|map(.message.usage.cacheRead//0)|add), cache_write:($a|map(.message.usage.cacheWrite//0)|add), cost_usd:($a|map(.message.usage.cost.total//0)|add), model:($a|last|.message.model)}' "$f"); break;; esac
      done
    fi
    jq -c --argjson end "$(snap)" --argjson tok "$tok" --argjson now "$(date +%s)" \
      '. + {ended:$now, secs:($now-.started), end:$end} + {tokens:$tok}
       | .delta_5h = (if .start.p5h!=null and .end.p5h!=null then (.end.p5h-.start.p5h) else null end)' "$m" >> "$LOG" ;;
  report) n=${1:-50}; [ -s "$LOG" ] || { echo "no data yet ($LOG)"; exit 0; }
    tail -n "$n" "$LOG" | jq -rs '
      def r: (.*10|round)/10;
      group_by(.profile) | map({p:.[0].profile, runs:length,
        calls:(map(.tokens.calls//0)|add/length|r), cr:(map(.tokens.cache_read//0)|add/length|floor),
        cw:(map(.tokens.cache_write//0)|add/length|floor), usd:(map(.tokens.cost_usd//0)|add/length*1000|round/1000), out:(map(.tokens.output//0)|add/length|floor),
        secs:(map(.secs)|add/length|floor), d5:(map(.delta_5h//0)|add)})
      | (["PROFILE","RUNS","CALLS","CACHE_R","CACHE_W","OUT","USD","SECS","SUM_Δ5h%"]|@tsv),
        (.[]|[.p,.runs,.calls,.cr,.cw,.out,.usd,.secs,.d5]|@tsv)' | column -t -s $'\t'
    echo "(averages per worker; Δ5h% is summed over the rows and has ~1% resolution, shared with all account activity)" ;;
  *) echo "usage: cloz-usage snap|start|record|report [N]" >&2; exit 1 ;;
esac
