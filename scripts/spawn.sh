#!/usr/bin/env bash
# spawn.sh <role> <skill> <task-id> <ticket-file> -> launches a worker in a new herdr pane.
# Worker is bound to ONE skill + ONE ticket; it answers via .sdd/inbox/<task-id>.md
set -euo pipefail
[ "${HERDR_ENV:-}" = 1 ] || { echo "not inside herdr" >&2; exit 1; }
role=$1 skill=$2 id=$3 ticket=$4
root=$(git rev-parse --show-toplevel); here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
read -r _ kind args < <(grep -E "^$role[[:space:]]" "$here/roles.conf") || { echo "unknown role $role" >&2; exit 1; }
mkdir -p "$root/.sdd/inbox" "$root/.sdd/questions"
pane=$(herdr pane split --current --direction down --no-focus --cwd "$root" | sed -n 's/.*"pane_id":"\([^"]*\)".*/\1/p')
# shellcheck disable=SC2086
herdr agent start "$id" --kind "$kind" --pane "$pane" -- $args >/dev/null 2>&1 || true # startup may report blocked
herdr agent wait "$id" --until idle --timeout 60000 >/dev/null
herdr agent prompt "$id" "/$skill Read $ticket. When done, write .sdd/inbox/$id.md per /worker-report. Be terse." >/dev/null
echo "$id $pane"
