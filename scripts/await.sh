#!/usr/bin/env bash
# await.sh <task-id>... -> blocks until each worker writes its inbox report (or blocks/dies), prints only the report, closes pane.
# Polls the file, not the agent status: status is idle right after prompt, before work starts.
set -euo pipefail
. "$(dirname "$(readlink -f "$0")")/lib.sh"
timeout=${CLOZ_TIMEOUT:-900}
here=$(dirname "$(readlink -f "$0")"); every=${CLOZ_USAGE_EVERY:-150}; last=$SECONDS; warned=0
# While workers run, re-check the budget every $every s (usage-now caches 60 s). Over the limit: warn and file ONE urgent decision.
# Never kills a worker: stopping half-done work wastes what was spent and can leave the repo broken. New spawns are already gated.
watch_budget() {
  [ $((SECONDS-last)) -ge "$every" ] || return 0; last=$SECONDS
  msg=$("$here/budget.sh" --check 2>&1 >/dev/null) && return 0; [ "$warned" = 1 ] && return 0; warned=1
  msg=$(echo "$msg" | tail -1 | sed "s/ Use cloz-spawn --force.*//"); echo "!! $msg Workers keep running; new spawns are queued. Decision filed."
  "$here/decide.sh" list --no-sweep 2>/dev/null | grep -q "Usage limit reached" && return 0
  "$here/decide.sh" new --from cloz-await --urgency now --title "Usage limit reached while workers run" --ctx "$msg Running: $*." \
    --opt "wait: let running workers finish, queue new spawns (cloz-spawn --drain after the reset)" \
    --opt "stop-low: stop the lowest-priority workers now (herdr pane close)" \
    --opt "force: keep spawning anyway (cloz-spawn --force)" --rec wait --default "wait" >/dev/null 2>&1 || true
}
for id in "$@"; do
  f="$CLOZ_DIR/inbox/$id.md"; t=0
  while [ ! -s "$f" ]; do
    st=$(herdr agent get "$id" 2>/dev/null | sed -n 's/.*"agent_status":"\([a-z]*\)".*/\1/p')
    [ -z "$st" ] && { echo "$id: agent gone, no report"; continue 2; }
    [ "$st" = blocked ] && { echo "$id: BLOCKED (herdr agent read $id --lines 30)"; continue 2; }
    [ $t -ge $timeout ] && { echo "$id: timeout"; continue 2; }
    watch_budget "$@"; sleep 3; t=$((t+3))
  done
  cat "$f"
  # Jira mirror (no-op unless CLOZ_JIRA_PROJECT): DONE -> review, FAIL/BLOCKED -> one-line comment. Humans close.
  case $(sed -n 's/^STATUS: *\([A-Z]*\).*/\1/p' "$f" | head -1) in
    DONE) "$(dirname "$(readlink -f "$0")")/jira.sh" move "$id" review "cloz: worker DONE" >/dev/null 2>&1 || true ;;
    FAIL|BLOCKED) "$(dirname "$(readlink -f "$0")")/jira.sh" comment "$id" "cloz: worker $(sed -n 's/^STATUS: *//p' "$f" | head -1), see inbox report" >/dev/null 2>&1 || true ;;
  esac
  "$(dirname "$(readlink -f "$0")")/usage-log.sh" record "$id" 2>/dev/null || true # usage dataset (best effort)
  pane=$(herdr agent get "$id" 2>/dev/null | sed -n 's/.*"pane_id":"\([^"]*\)".*/\1/p')
  [ -n "$pane" ] && herdr pane close "$pane" >/dev/null
done
