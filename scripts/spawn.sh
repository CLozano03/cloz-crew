#!/usr/bin/env bash
# spawn.sh <role> <skill> <task-id> <ticket-file> -> launches a worker in a new herdr pane.
# Worker is bound to ONE skill + ONE ticket; it answers via $CLOZ_DIR/inbox/<task-id>.md (outside the repo)
set -euo pipefail
. "$(dirname "$(readlink -f "$0")")/lib.sh"
[ "${HERDR_ENV:-}" = 1 ] || { echo "not inside herdr" >&2; exit 1; }
force=0; [ "${1:-}" = --force ] && { force=1; shift; }
[ "$force" = 1 ] || "$(dirname "$(readlink -f "$0")")/budget.sh" --check >&2 # exits 3 over budget
role=$1 skill=$2 id=$3 ticket=$4
here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
read -r _ kind args < <(grep -E "^$role[[:space:]]" "$here/roles.conf") || { echo "unknown role $role" >&2; exit 1; }
# Workers live in their own tab ("cloz-workers"), never in the orchestrator's tab.
label="cloz-workers-$(basename "$root")"
tab=$(herdr tab list | jq -r --arg l "$label" '.result.tabs[]|select(.label==$l)|.tab_id' | head -1)
if [ -z "$tab" ]; then
  tab=$(herdr tab create --cwd "$root" --label "$label" --no-focus | jq -r '.result.tab.tab_id')
  pane=$(herdr pane list | jq -r --arg t "$tab" '.result.panes[]|select(.tab_id==$t)|.pane_id' | head -1)
else
  last=$(herdr pane list | jq -r --arg t "$tab" '[.result.panes[]|select(.tab_id==$t)]|last|.pane_id')
  pane=$(herdr pane split "$last" --direction down --no-focus --cwd "$root" | jq -r '.result.pane.pane_id')
fi
[ "$kind" = claude ] && args="$args --add-dir $CLOZ_DIR" # let claude write outside the repo
args="$args ${CLOZ_AGENT_ARGS:-}" # optional per-spawn extra CLI args, e.g. CLOZ_AGENT_ARGS="--permission-mode acceptEdits"
slash="/$skill" report="/cloz-worker-report"
if [ "$kind" = pi ]; then
  # herdr starts the `pi` found on PATH: make this pane's shell resolve it to the cloz-pi runtime and config (see clozpi --print-env).
  herdr pane run "$pane" 'eval "$(clozpi --print-env)"' >/dev/null; sleep 1
  slash="/skill:$skill" report="/skill:cloz-worker-report" # pi exposes skills as /skill:<name>
fi
# shellcheck disable=SC2086
herdr agent start "$id" --kind "$kind" --pane "$pane" -- $args >/dev/null 2>&1 || true # startup may report blocked
herdr agent wait "$id" --until idle --timeout 60000 >/dev/null
herdr agent prompt "$id" "$slash Read $ticket. When done, write $CLOZ_DIR/inbox/$id.md per $report (need a human decision? see $report). Be terse." >/dev/null
echo "$id $pane"
