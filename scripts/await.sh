#!/usr/bin/env bash
# await.sh <task-id>... -> blocks until each worker writes its inbox report (or blocks/dies), prints only the report, closes pane.
# Polls the file, not the agent status: status is idle right after prompt, before work starts.
set -euo pipefail
. "$(dirname "$(readlink -f "$0")")/lib.sh"
# In clozpi the crew-inbox extension pushes reports: blocking here freezes the orchestrator. --force overrides.
if [ "${CLOZ_PUSH:-}" = 1 ] && [ "${1:-}" != --force ]; then
  echo "cloz-await refused: reports are pushed to you (crew-inbox). End your turn now with one line ('workers running'); do NOT poll or await."; exit 0
fi
[ "${1:-}" = --force ] && shift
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
    --opt "wait: let running workers finish, queue new spawns (they launch by themselves after the reset)" \
    --opt "stop-low: stop the lowest-priority workers now (herdr pane close)" \
    --opt "force: keep spawning anyway (cloz-spawn --force)" --rec wait --default "wait" >/dev/null 2>&1 || true
}

queued() { # id -> true when it waits in the spawn queue of this project (no worker exists yet)
  local f; for f in "${CLOZ_HOME:-$HOME/.local/state/cloz}"/queue/*.json; do
    [ -f "$f" ] && [ "$(jq -r .id "$f")" = "$1" ] && [ "$(jq -r .root "$f")" = "$root" ] && return 0; done; return 1; }
for id in "$@"; do
  f="$CLOZ_DIR/inbox/$id.md"; t=0
  if [ ! -s "$f" ] && queued "$id"; then # never wait on a worker that has not started
    echo "$id: QUEUED (spawn blocked by budget/quota; not running)"
    CLOZ_PUSH_URL= CLOZ_PUSH_DESKTOP= notify_human "Worker $id is QUEUED" "cloz-await does not wait on queued workers." \
      "wait: do other work, it launches from the queue by itself" "raise: raise the quota/budget key in ~/.config/cloz/budget.conf; the queue drains within 5 minutes" "direct: do the ticket directly"
    continue
  fi
  while [ ! -s "$f" ]; do
    st=$(herdr agent get "$(agent_name "$id")" 2>/dev/null | sed -n 's/.*"agent_status":"\([a-z]*\)".*/\1/p')
    [ -z "$st" ] && { close_worker_pane "$id"; echo "$id: agent gone, no report"; notify_human "Worker $id died without a report" "No inbox report and no agent." "retry: cloz-spawn it again" "direct: do the ticket directly" "drop: abandon this ticket"; continue 2; }
    [ "$st" = blocked ] && { echo "$id: BLOCKED (herdr agent read $(agent_name "$id") --lines 30)"; notify_human "Worker $id is BLOCKED" "Waiting on a dialog or a decision." "read: herdr agent read $(agent_name "$id") --lines 30, then answer" "direct: do the ticket directly"; continue 2; }
    [ $t -ge $timeout ] && { echo "$id: timeout"; continue 2; }
    watch_budget "$@"; sleep 3; t=$((t+3))
  done
  "$here/finish.sh" "$id"
done
# Pending worker decisions: always surfaced, so none waits unseen.
if [ "$("$here/decide.sh" list --no-sweep | head -1)" != none ]; then
  echo "== pending decisions (cloz-decide list) =="; "$here/decide.sh" list
  "$here/decide.sh" pending --json
fi
