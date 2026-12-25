#!/usr/bin/env bash
# budget.sh [--check] -> weighted usage in the rolling window from Claude Code logs AND pi (clozpi) sessions, plus the real
# plan window % from clozpi's usage.json (Anthropic headers). Pure arithmetic, no model.
# --check exits 3 when either gate trips (used by cloz-spawn):
#   1. weighted units >= BLOCK_AT*LIMIT (LIMIT>0)
#   2. real plan % (live from usage-now.sh, else usage.json if fresher than USAGE_MAX_AGE_MIN): 5h >= BLOCK_PCT or 7d >= BLOCK_PCT_7D
# The config file is shell, so it is read here; the logic is lib/budget.mts, run by Node directly (no build step).
set -euo pipefail
_bp=${BLOCK_PCT:-}; _b7=${BLOCK_PCT_7D:-}
. ~/.config/cloz/budget.conf
[ -z "$_bp" ] || BLOCK_PCT=$_bp; [ -z "$_b7" ] || BLOCK_PCT_7D=$_b7  # env overrides the conf
BLOCK_PCT=${BLOCK_PCT:-90}; BLOCK_PCT_7D=${BLOCK_PCT_7D:-95}; USAGE_MAX_AGE_MIN=${USAGE_MAX_AGE_MIN:-30}
PI_DIR="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"
since=$(date -u -d "-${WINDOW_HOURS} hours" +%Y-%m-%dT%H:%M:%SZ)
mm=$((WINDOW_HOURS*60+5))
export WINDOW_HOURS LIMIT BLOCK_AT W_haiku W_sonnet W_opus K_in K_cache_write K_cache_read K_out BLOCK_PCT BLOCK_PCT_7D USAGE_MAX_AGE_MIN
exec node "$(dirname "$(readlink -f "$0")")/lib/run-ts.mjs" budget.mts "$since" "$mm" "$PI_DIR" "$@"
