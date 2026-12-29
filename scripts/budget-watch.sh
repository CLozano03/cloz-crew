#!/usr/bin/env bash
# budget-watch.sh -> one budget check while workers run (used by the clozpi crew-inbox heartbeat; cloz-await has its own loop).
# Over the limit: print one "!! ..." line and file ONE urgent decision (no duplicates). Never kills a worker. Silent when fine.
# Known to be back under it: close that decision in every project (the account is shared); left open, it would hide the next limit.
set -uo pipefail
here=$(dirname "$(readlink -f "$0")")
mine() { "$here/decide.sh" list --no-sweep "$@" 2>/dev/null | grep -E '\] cloz-(budget-watch|await): Usage limit reached while workers run$'; }
if msg=$("$here/budget.sh" --check 2>&1); then
  [[ $msg == *"plan 5h="* ]] || exit 0 # usage unknown: it proves nothing
  mine --project all | while read -r id _; do
    # a cached reading has no 7d figure, so it says nothing about a 7d limit
    [[ $msg == *" 7d="* ]] || ! "$here/decide.sh" show "$id" | grep -q "plan 7d" || continue
    "$here/decide.sh" answer "$id" "closed by cloz: usage is back under the limit" >/dev/null 2>&1 && echo "Decision $id no longer needed: usage is back under the limit."
  done
  exit 0
fi
msg=$(echo "$msg" | tail -1 | sed "s/ Use cloz-spawn --force.*//")
[ -z "$(mine)" ] || exit 0
echo "!! $msg Workers keep running; new spawns are queued. Decision filed (cloz-decide list)."
"$here/decide.sh" new --from cloz-budget-watch --urgency now --title "Usage limit reached while workers run" --ctx "$msg" \
  --opt "wait: let running workers finish, queue new spawns (they launch by themselves after the reset)" \
  --opt "stop-low: stop the lowest-priority workers now (herdr pane close)" \
  --opt "force: keep spawning anyway (cloz-spawn --force)" --rec wait --default "wait" >/dev/null 2>&1 || true
