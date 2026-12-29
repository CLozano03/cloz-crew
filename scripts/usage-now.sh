#!/usr/bin/env bash
# usage-now.sh [max_age_s] -> live plan usage as one JSON line {at,p5h,r5h,p7d,r7d} (percent 0-100, reset ISO), or exit 1.
# Source: Anthropic's UNDOCUMENTED /api/oauth/usage, called with the pi OAuth token (read-only, never refreshed or printed).
# Account: PI_ACCOUNT, else the /accounts default (what new sessions and workers use), else pi's built-in login.
# Cached ~60s so gates can call it freely. Callers must treat failure as "unknown" and fall back (budget.sh does).
set -euo pipefail
S="${CLOZ_HOME:-$HOME/.local/state/cloz}"; mkdir -p "$S"; C="$S/usage-live.json"
PI_DIR="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"; max=${1:-60}; now=$(date +%s); A="$PI_DIR/pi-accounts.json"
if [ -s "$C" ] && [ $((now - $(stat -c %Y "$C"))) -lt "$max" ] && [ ! "$A" -nt "$C" ]; then cat "$C"; exit 0; fi
name=${PI_ACCOUNT:-$(jq -r '.providers.anthropic.active // empty' "$A" 2>/dev/null || true)}
if [ -n "$name" ] && [ "$name" != default ]; then f=$A; else f="$PI_DIR/auth.json"; name=""; fi
tok=$(jq -r --arg a "$name" --argjson n "$(date +%s%3N)" '(if $a == "" then .anthropic else .providers.anthropic.accounts[$a] end)
  | select(.expires > $n) | .access // empty' "$f" 2>/dev/null) || true
[ -n "$tok" ] || exit 1
# token goes through stdin config, not argv (keeps it out of `ps`)
out=$(printf 'header = "Authorization: Bearer %s"\n' "$tok" | curl -sf -m 10 -K - -H "anthropic-beta: oauth-2025-04-20" \
      https://api.anthropic.com/api/oauth/usage) || exit 1
echo "$out" | jq -ce --argjson now "$now" 'select(.five_hour != null) |
  {at:$now, p5h:(.five_hour.utilization_precise // .five_hour.utilization), r5h:.five_hour.resets_at,
   p7d:(.seven_day.utilization_precise // .seven_day.utilization), r7d:.seven_day.resets_at}' > "$C.tmp" || exit 1
mv "$C.tmp" "$C"; cat "$C"
