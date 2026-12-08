#!/usr/bin/env bash
# send.sh <agent-name> <message>  -> agent-to-agent message (short; put long content in $CLOZ_DIR files and send the path)
set -euo pipefail
herdr agent prompt "$1" "[from ${HERDR_AGENT_NAME:-orchestrator}] $2" >/dev/null
