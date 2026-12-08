#!/usr/bin/env bash
# budget.sh [--check] -> prints weighted usage in the rolling window from Claude session logs.
# --check exits 3 when LIMIT>0 and usage >= BLOCK_AT*LIMIT (used by cloz-spawn). Pure arithmetic, no model.
set -euo pipefail
. ~/.config/cloz/budget.conf
since=$(date -u -d "-${WINDOW_HOURS} hours" +%Y-%m-%dT%H:%M:%SZ)
used=$(find ~/.claude/projects -name '*.jsonl' -mmin -$((WINDOW_HOURS*60+5)) -print0 | xargs -0 -r cat 2>/dev/null |
  jq -s --arg s "$since" --argjson wh "$W_haiku" --argjson ws "$W_sonnet" --argjson wo "$W_opus" \
    --argjson ki "$K_in" --argjson kw "$K_cache_write" --argjson kr "$K_cache_read" --argjson ko "$K_out" '
  [.[]|select(.type=="assistant" and .message.usage and .timestamp>=$s)]
  | group_by(.message.id) | map(last)
  | map(.message as $m | $m.usage as $u
      | (if ($m.model|test("haiku")) then $wh elif ($m.model|test("opus")) then $wo else $ws end) as $w
      | $w*(($u.input_tokens//0)*$ki + ($u.cache_creation_input_tokens//0)*$kw + ($u.cache_read_input_tokens//0)*$kr + ($u.output_tokens//0)*$ko))
  | add // 0 | floor')
if [ "$LIMIT" = 0 ]; then echo "used=$used units/${WINDOW_HOURS}h limit=uncalibrated (never blocks)"; exit 0; fi
pct=$(awk -v u="$used" -v l="$LIMIT" 'BEGIN{printf "%.0f",100*u/l}')
echo "used=$used units/${WINDOW_HOURS}h = ${pct}% of LIMIT=$LIMIT"
if [ "${1:-}" = --check ] && awk -v u="$used" -v l="$LIMIT" -v b="$BLOCK_AT" 'BEGIN{exit !(u>=b*l)}'; then
  echo "BUDGET BLOCK: >= ${BLOCK_AT} of limit. Use cloz-spawn --force to override." >&2; exit 3; fi
