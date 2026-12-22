#!/usr/bin/env bash
# place.sh <root> <profile> -> prints the herdr pane id where a worker of <profile> must run. Deterministic, no LLM.
# Layout: one workspace per project (label = project dir name, or the one given as 3rd arg); inside it one tab per profile, "worker-<profile>"
# (e.g. worker-implement, worker-review), one pane per worker. A tab holds at most CLOZ_MAX_PANES_PER_TAB panes (default 4);
# the next worker opens "worker-<profile>-2", "-3"... Never uses the orchestrator's tab. CLOZ_TAB overrides the tab name (cloz-serve).
set -euo pipefail
root=${1:?root} prof=${2:?profile}
max=${CLOZ_MAX_PANES_PER_TAB:-4}
# default label = the MAIN repo's dir name, so every git worktree of a project shares one workspace (cwd stays the worktree)
main=$(git -C "$root" rev-parse --path-format=absolute --git-common-dir 2>/dev/null | sed 's|/\.git$||' || true)
wlabel=${3:-$(basename "${main:-$root}")} # 3rd arg / CLOZ_WORKSPACE: themed workspace shared by several projects
name=${CLOZ_TAB:-worker-$prof}
ws=$(herdr workspace list | jq -r --arg l "$wlabel" '.result.workspaces[]|select(.label==$l)|.workspace_id' | head -1)
if [ -z "$ws" ]; then
  created=$(herdr workspace create --cwd "$root" --label "$wlabel" --no-focus)
  ws=$(echo "$created" | jq -r '.result.workspace.workspace_id')
  tab=$(echo "$created" | jq -r '.result.root_pane.tab_id')
  herdr tab rename "$tab" "$name" >/dev/null 2>&1 || true
  echo "$created" | jq -r '.result.root_pane.pane_id'; exit 0
fi
tabs=$(herdr tab list); panes=$(herdr pane list)
n=1
while :; do
  label=$name; [ $n -gt 1 ] && label="$label-$n"
  tab=$(echo "$tabs" | jq -r --arg w "$ws" --arg l "$label" '.result.tabs[]|select(.workspace_id==$w and .label==$l)|.tab_id' | head -1)
  if [ -z "$tab" ]; then
    tab=$(herdr tab create --workspace "$ws" --cwd "$root" --label "$label" --no-focus | jq -r '.result.tab.tab_id')
    herdr pane list | jq -r --arg t "$tab" '.result.panes[]|select(.tab_id==$t)|.pane_id' | head -1; exit 0
  fi
  cnt=$(echo "$panes" | jq -r --arg t "$tab" '[.result.panes[]|select(.tab_id==$t)]|length')
  if [ "$cnt" -lt "$max" ]; then
    last=$(echo "$panes" | jq -r --arg t "$tab" '[.result.panes[]|select(.tab_id==$t)]|last|.pane_id')
    herdr pane split "$last" --direction down --no-focus --cwd "$root" | jq -r '.result.pane.pane_id'; exit 0
  fi
  n=$((n+1))
done
