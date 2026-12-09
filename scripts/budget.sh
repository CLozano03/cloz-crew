#!/usr/bin/env bash
# budget.sh [--check] -> weighted usage in the rolling window from Claude Code logs AND pi (clozpi) sessions, plus the real
# plan window % from clozpi's usage.json (Anthropic headers). Pure arithmetic, no model.
# --check exits 3 when either gate trips (used by cloz-spawn):
#   1. weighted units >= BLOCK_AT*LIMIT (LIMIT>0)
#   2. real plan % (live from usage-now.sh, else usage.json if fresher than USAGE_MAX_AGE_MIN): 5h >= BLOCK_PCT or 7d >= BLOCK_PCT_7D
set -euo pipefail
_bp=${BLOCK_PCT:-}; _b7=${BLOCK_PCT_7D:-}
. ~/.config/cloz/budget.conf
[ -z "$_bp" ] || BLOCK_PCT=$_bp; [ -z "$_b7" ] || BLOCK_PCT_7D=$_b7  # env overrides the conf
BLOCK_PCT=${BLOCK_PCT:-90}; BLOCK_PCT_7D=${BLOCK_PCT_7D:-95}; USAGE_MAX_AGE_MIN=${USAGE_MAX_AGE_MIN:-30}
PI_DIR="${PI_CODING_AGENT_DIR:-$HOME/.cloz-pi/agent}"
since=$(date -u -d "-${WINDOW_HOURS} hours" +%Y-%m-%dT%H:%M:%SZ)
mm=$((WINDOW_HOURS*60+5))
# Normalise both log formats to {id, ts, model, in, cw, cr, out}, de-duplicate by id, weight, sum.
sum() { # $1 = source label, stdin = jsonl
  jq -s --arg s "$since" --arg src "$1" --argjson wh "$W_haiku" --argjson ws "$W_sonnet" --argjson wo "$W_opus" \
    --argjson ki "$K_in" --argjson kw "$K_cache_write" --argjson kr "$K_cache_read" --argjson ko "$K_out" '
  [.[] | if $src=="claude"
      then select(.type=="assistant" and .message.usage) | {id:.message.id, ts:.timestamp, m:.message.model, u:.message.usage,
             i:(.message.usage.input_tokens//0), w:(.message.usage.cache_creation_input_tokens//0), r:(.message.usage.cache_read_input_tokens//0), o:(.message.usage.output_tokens//0)}
      else select(.message.role=="assistant" and .message.usage) | {id:(.id//.message.responseId//.timestamp), ts:.timestamp, m:.message.model, u:.message.usage,
             i:(.message.usage.input//0), w:(.message.usage.cacheWrite//0), r:(.message.usage.cacheRead//0), o:(.message.usage.output//0)} end
      | select(.ts>=$s)]
  | group_by(.id) | map(last)
  | map((.m//"" ) as $m | (if ($m|test("haiku")) then $wh elif ($m|test("opus")) then $wo else $ws end) * (.i*$ki + .w*$kw + .r*$kr + .o*$ko))
  | add // 0 | floor'
}
files() { find "$1" -name '*.jsonl' -mmin -"$mm" -print0 2>/dev/null | xargs -0 -r cat 2>/dev/null; }
u_claude=$(files ~/.claude/projects | sum claude)
u_pi=$(files "$PI_DIR/sessions" | sum pi)
used=$((u_claude + u_pi))
# Real plan windows (account-wide). Live from Anthropic when possible, else clozpi's usage.json if fresh; empty = unknown.
here=$(dirname "$(readlink -f "$0")"); real=""; real7=""; src=""
if live=$("$here/usage-now.sh" 2>/dev/null) && [ -n "$live" ]; then
  real=$(jq -r '.p5h' <<<"$live"); real7=$(jq -r '.p7d' <<<"$live"); src=live
else
  real=$(jq -r --argjson now "$(date +%s%3N)" --argjson max "$USAGE_MAX_AGE_MIN" \
    'select(($now-.at)/60000 <= $max) | .windows[]? | select(.label|test("hour")) | .percent' "$PI_DIR/usage.json" 2>/dev/null || true)
  [ -n "$real" ] && src=cached
fi
line="used=$used units/${WINDOW_HOURS}h (claude=$u_claude pi=$u_pi)"
if [ -n "$real" ]; then line="$line · plan 5h=$(printf %.1f "$real")%${real7:+ 7d=$(printf %.1f "$real7")%} ($src)"; else line="$line · plan unknown"; fi
block=""
if [ "$LIMIT" != 0 ]; then
  pct=$(awk -v u="$used" -v l="$LIMIT" 'BEGIN{printf "%.0f",100*u/l}'); line="$line · ${pct}% of LIMIT=$LIMIT"
  awk -v u="$used" -v l="$LIMIT" -v b="$BLOCK_AT" 'BEGIN{exit !(u>=b*l)}' && block="units >= ${BLOCK_AT} of LIMIT"
else line="$line · LIMIT uncalibrated"; fi
ge() { awk -v a="$1" -v b="$2" 'BEGIN{exit !(a>=b)}'; }
[ -n "$real" ] && ge "$real" "$BLOCK_PCT" && block="${block:+$block; }plan 5h ${real}% >= ${BLOCK_PCT}%"
[ -n "$real7" ] && ge "$real7" "$BLOCK_PCT_7D" && block="${block:+$block; }plan 7d ${real7}% >= ${BLOCK_PCT_7D}%"
echo "$line"
if [ "${1:-}" = --check ] && [ -n "$block" ]; then
  echo "BUDGET BLOCK: $block. Use cloz-spawn --force to override." >&2; exit 3; fi
