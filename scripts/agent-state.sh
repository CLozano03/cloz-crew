#!/usr/bin/env bash
# agent-state.sh <state-dir> [id...] -> "<id>\t<state>" per agent (state may be empty = reviewed, nothing left). Read-only; needs no git repo.
# No ids: every id found under inbox/, panes/ and agents/. Used by cloz-web, same function as status.sh --json.
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
CLOZ_DIR=${1:?state-dir}; shift
. "$here/lib/agent-state.sh"
if [ $# -eq 0 ]; then
  for f in "$CLOZ_DIR"/inbox/*; do [ -e "$f" ] && { [ -r "$f" ] || { echo "unreadable: $f" >&2; exit 1; }; }; done
  set -- $(cd "$CLOZ_DIR" && { ls inbox 2>/dev/null | sed 's/\.md$//'; ls panes agents 2>/dev/null; } | sort -u)
fi
proj=$(basename "$CLOZ_DIR" | sed 's/-[0-9]*$//')
dec=$("$here/decide.sh" list --no-sweep --project "$proj" 2>/dev/null || echo none)
for id in "$@"; do printf '%s\t%s\n' "$id" "$(agent_state "$id")"; done
