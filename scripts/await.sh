#!/usr/bin/env bash
# await.sh <task-id>... -> blocks until each worker writes its inbox report (or blocks/dies), prints only the report, closes pane.
# Polls the file, not the agent status: status is idle right after prompt, before work starts.
set -euo pipefail
. "$(dirname "$(readlink -f "$0")")/lib.sh"
timeout=${CLOZ_TIMEOUT:-900}
for id in "$@"; do
  f="$CLOZ_DIR/inbox/$id.md"; t=0
  while [ ! -s "$f" ]; do
    st=$(herdr agent get "$id" 2>/dev/null | sed -n 's/.*"agent_status":"\([a-z]*\)".*/\1/p')
    [ -z "$st" ] && { echo "$id: agent gone, no report"; continue 2; }
    [ "$st" = blocked ] && { echo "$id: BLOCKED (herdr agent read $id --lines 30)"; continue 2; }
    [ $t -ge $timeout ] && { echo "$id: timeout"; continue 2; }
    sleep 3; t=$((t+3))
  done
  cat "$f"
  "$(dirname "$(readlink -f "$0")")/usage-log.sh" record "$id" 2>/dev/null || true # usage dataset (best effort)
  pane=$(herdr agent get "$id" 2>/dev/null | sed -n 's/.*"pane_id":"\([^"]*\)".*/\1/p')
  [ -n "$pane" ] && herdr pane close "$pane" >/dev/null
done
