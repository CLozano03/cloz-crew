#!/usr/bin/env bash
# web.sh -> cloz-web: read-only board on http://127.0.0.1:${CLOZ_WEB_PORT:-8787} (GET only; never writes state).
#   /state.json  every project dir under $CLOZ_HOME with an inbox/: agents {id,state,intent,last}, inbox (open decisions + messages to human),
#                waits {from,to}, nodes (graph); a failing project gets {"error":...}.
#   /            static page, one card per agent, polls /state.json every 5 s.
# Agent state: the six states, derived by scripts/agent-state.sh (shared with status.sh --json); empty (reviewed) = null.
# intent = first progress line, last = latest one (cloz-progress logs).
exec python3 "$(dirname "$(readlink -f "$0")")/lib/web.py" "$@"
