#!/usr/bin/env bash
# budget-watch.sh -> one budget check while workers run (used by the clozpi crew-inbox heartbeat; cloz-await has its own loop).
# Over the limit: print one "!! ..." line and file ONE urgent decision (no duplicates). Never kills a worker. Silent when fine.
set -uo pipefail
here=$(dirname "$(readlink -f "$0")")
msg=$("$here/budget.sh" --check 2>&1 >/dev/null) && exit 0
msg=$(echo "$msg" | tail -1 | sed "s/ Use cloz-spawn --force.*//")
"$here/decide.sh" list --no-sweep 2>/dev/null | grep -q "Usage limit reached" && exit 0
echo "!! $msg Workers keep running; new spawns are queued. Decision filed (cloz-decide list)."
"$here/decide.sh" new --from cloz-budget-watch --urgency now --title "Usage limit reached while workers run" --ctx "$msg" \
  --opt "wait: let running workers finish, queue new spawns (they launch by themselves after the reset)" \
  --opt "stop-low: stop the lowest-priority workers now (herdr pane close)" \
  --opt "force: keep spawning anyway (cloz-spawn --force)" --rec wait --default "wait" >/dev/null 2>&1 || true
