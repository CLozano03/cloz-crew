#!/usr/bin/env bash
# quota.sh check | record <id> <role> | status -> spawn quotas from a ledger (pure arithmetic, no model).
#   check   exit 5 with a reason when MAX_SPAWN_HOUR / MAX_SPAWN_DAY / MAX_CONCURRENT would be exceeded (used by cloz-spawn)
#   record  appends one ledger line (called by cloz-spawn after a successful launch)
set -euo pipefail
. ~/.config/cloz/budget.conf
S="${CLOZ_HOME:-$HOME/.local/state/cloz}"; L="$S/spawns.jsonl"; mkdir -p "$S"; touch "$L"
H=${MAX_SPAWN_HOUR:-8}; D=${MAX_SPAWN_DAY:-60}; C=${MAX_CONCURRENT:-4}
now=$(date +%s)
n_since() { jq -s --argjson t "$1" '[.[]|select(.t>=$t)]|length' "$L"; }
alive() { # ledger ids (last 24h) that herdr still lists as live agents; 0 if herdr is unreachable
  command -v herdr >/dev/null && live=$(herdr agent list 2>/dev/null | jq -r '.result.agents[]?.agent' 2>/dev/null) || { echo 0; return; }
  jq -r --argjson t $((now-86400)) 'select(.t>=$t)|.id' "$L" | sort -u | grep -Fxc -f <(printf '%s\n' "$live") || true; }
case "${1:-status}" in
  record) jq -cn --arg id "$2" --arg role "${3:-}" --argjson t "$now" '{t:$t,id:$id,role:$role}' >> "$L" ;;
  status|check)
    h=$(n_since $((now-3600))); d=$(n_since $((now-86400))); c=$(alive)
    msg="spawns: ${h}/${H} last hour · ${d}/${D} last 24h · ${c}/${C} alive"
    why=""
    [ "$h" -ge "$H" ] && why="hourly spawn quota ($h/$H)"
    [ "$d" -ge "$D" ] && why="${why:+$why; }daily spawn quota ($d/$D)"
    [ "$c" -ge "$C" ] && why="${why:+$why; }concurrent workers ($c/$C)"
    if [ "$1" = status ]; then echo "$msg"; exit 0; fi
    [ -z "$why" ] || { echo "QUOTA BLOCK: $why." >&2; exit 5; } ;;
  *) echo "usage: cloz-quota check|record <id> <role>|status" >&2; exit 2 ;;
esac
