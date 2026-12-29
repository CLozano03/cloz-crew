#!/usr/bin/env bash
# usage-log.sh snap | start <id> <profile> <skill> <kind> | record <id> | report [N] | score [days]
# Builds a dataset of what each worker costs, to learn how a subscription is spent.
# - start:  snapshot of the subscription windows (5h/7d %) when the worker is spawned  -> $CLOZ_DIR/meta/<id>.json
# - record: on report, snapshot again + the worker's own token usage from its pi session -> $CLOZ_HOME/usage.jsonl
# Window % comes from clozpi's usage.json (Anthropic headers, ~1% resolution, shared by EVERYTHING on the account),
# so one worker's delta is noisy; tokens are exact per worker. Over many rows, tokens vs. %-delta calibrates LIMIT.
set -euo pipefail
LOG="${CLOZ_USAGE_LOG:-${CLOZ_HOME:-$HOME/.local/state/cloz}/usage.jsonl}"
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
  record) exec node "$(dirname "$(readlink -f "$0")")/lib/run-ts.mjs" usage.mts "$1" ;; # also called in-process by lib/finish.mts
  score) exec python3 "$(dirname "$(readlink -f "$0")")/score.py" "$@" ;; # cost per merged ticket that stayed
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
  *) echo "usage: cloz-usage-log snap|start|record|report [N]|score [days]" >&2; exit 1 ;;
esac
