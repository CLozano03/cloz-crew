#!/usr/bin/env bash
# usage-now.sh [max_age_s] -> live plan usage as one JSON line {at,p5h,r5h,p7d,r7d} (percent 0-100, reset ISO), or exit 1.
# Source: Anthropic's UNDOCUMENTED /api/oauth/usage, called with the pi OAuth token (read-only, never refreshed or printed).
# Cached ~60s so gates can call it freely. Callers must treat failure as "unknown" and fall back (budget.sh does).
set -euo pipefail
S="${CLOZ_HOME:-$HOME/.local/state/cloz}"; mkdir -p "$S"; C="$S/usage-live.json"
PI_DIR="${PI_CODING_AGENT_DIR:-$HOME/.cloz-pi/agent}"; max=${1:-60}; now=$(date +%s)
if [ -s "$C" ] && [ $((now - $(stat -c %Y "$C"))) -lt "$max" ]; then cat "$C"; exit 0; fi
tok=$(jq -r --argjson n "$(date +%s%3N)" '.anthropic | select(.expires > $n) | .access // empty' "$PI_DIR/auth.json" 2>/dev/null) || true
[ -n "$tok" ] || exit 1
# token goes through stdin config, not argv (keeps it out of `ps`)
out=$(printf 'header = "Authorization: Bearer %s"\n' "$tok" | curl -sf -m 10 -K - -H "anthropic-beta: oauth-2025-04-20" \
      https://api.anthropic.com/api/oauth/usage) || exit 1
echo "$out" | jq -ce --argjson now "$now" 'select(.five_hour != null) |
  {at:$now, p5h:(.five_hour.utilization_precise // .five_hour.utilization), r5h:.five_hour.resets_at,
   p7d:(.seven_day.utilization_precise // .seven_day.utilization), r7d:.seven_day.resets_at}' > "$C.tmp" || exit 1
mv "$C.tmp" "$C"; cat "$C"
