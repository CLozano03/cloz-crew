#!/usr/bin/env bash
# start.sh -> read-only briefing: where am I after a reboot / from scratch? Changes nothing but this tab's label (orchestrate-<repo>).
S="${CLOZ_HOME:-$HOME/.local/state/cloz}"
[ "${HERDR_ENV:-}" = 1 ] && [ -n "${HERDR_TAB_ID:-}" ] && [ -z "${CLOZ_WORKER:-}" ] && repo=$(git rev-parse --show-toplevel 2>/dev/null) \
  && herdr tab rename "$HERDR_TAB_ID" "orchestrate-$(basename "$repo")" >/dev/null 2>&1 # so several orchestrators are told apart; best effort
echo "== Env"; echo "HERDR_ENV=${HERDR_ENV:-unset}"; for c in cloz-spawn pi herdr jq; do command -v $c >/dev/null && echo "ok $c" || echo "MISSING $c"; done
echo "== Profiles"; cloz-profiles list 2>&1 | head -10
echo "== Tickets"; cloz-status 2>&1 | head -8
echo "== Budget";   cloz-budget 2>&1 | head -1; cloz-quota status 2>&1 | head -1
echo "== Queued spawns"; cloz-queue list 2>&1 | head -10
echo "== Decisions waiting for you"; cloz-decide list
echo "== Journal (last session)"; [ -f "$S/journal.md" ] && tail -n 15 "$S/journal.md" || echo "none yet"
echo "== Agents/panes alive"
if [ "${HERDR_ENV:-}" = 1 ]; then herdr agent list 2>/dev/null | jq -r '.result.agents[]|"\(.agent) \(.agent_status) \(.cwd)"' || echo "herdr unreachable"; else echo "not inside herdr"; fi
echo "== Git hygiene"; "$(dirname "$(readlink -f "$0")")/tidy-check.sh" 2>&1
here=$(dirname "$(readlink -f "$0")")
echo "== Dream"; "$here/dream.sh" due && echo "DREAM DUE (>12h): the project timer runs it; to install it see ${here%/scripts}/docs/DREAMING.md, \"Instalar el timer\"" || echo "done in the last 12h"
echo "== Timers (pulso, CI watcher)"; systemctl --user list-timers --no-legend 2>/dev/null | grep -i cloz || echo "none installed"
"$here/heartbeat.sh" status 2>/dev/null | grep "^heartbeat timer: off" # nothing when on, or without a user systemd
echo "== Projects with pending work"
for d in "$S"/*-[0-9]*/; do [ -d "$d" ] || continue; n=$(ls "$d/inbox" 2>/dev/null | wc -l); echo "$(basename "$d"): $n reports"; done | head
