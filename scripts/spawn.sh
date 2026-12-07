#!/usr/bin/env bash
# spawn.sh <role> <skill> <task-id> <ticket-file> -> launches a worker in a new herdr pane.
# Worker is bound to ONE skill + ONE ticket; it answers via .sdd/inbox/<task-id>.md
set -euo pipefail
[ "${HERDR_ENV:-}" = 1 ] || { echo "not inside herdr" >&2; exit 1; }
role=$1 skill=$2 id=$3 ticket=$4
root=$(git rev-parse --show-toplevel); here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
read -r _ kind args < <(grep -E "^$role[[:space:]]" "$here/roles.conf") || { echo "unknown role $role" >&2; exit 1; }
mkdir -p "$root/.sdd/inbox" "$root/.sdd/questions"
# Workers live in their own tab ("sdd-workers"), never in the orchestrator's tab.
label="sdd-workers-$(basename "$root")"
tab=$(herdr tab list | jq -r --arg l "$label" '.result.tabs[]|select(.label==$l)|.tab_id' | head -1)
if [ -z "$tab" ]; then
  tab=$(herdr tab create --cwd "$root" --label "$label" --no-focus | jq -r '.result.tab.tab_id')
  pane=$(herdr pane list | jq -r --arg t "$tab" '.result.panes[]|select(.tab_id==$t)|.pane_id' | head -1)
else
  last=$(herdr pane list | jq -r --arg t "$tab" '[.result.panes[]|select(.tab_id==$t)]|last|.pane_id')
  pane=$(herdr pane split "$last" --direction down --no-focus --cwd "$root" | jq -r '.result.pane.pane_id')
fi
# shellcheck disable=SC2086
herdr agent start "$id" --kind "$kind" --pane "$pane" -- $args >/dev/null 2>&1 || true # startup may report blocked
herdr agent wait "$id" --until idle --timeout 60000 >/dev/null
herdr agent prompt "$id" "/$skill Read $ticket. When done, write .sdd/inbox/$id.md per /worker-report. Be terse." >/dev/null
echo "$id $pane"
