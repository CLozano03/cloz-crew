#!/usr/bin/env bash
# spawn.sh <role> <skill> <task-id> <ticket-file> -> launches a worker in a new herdr pane.
# Worker is bound to ONE skill + ONE ticket; it answers via $CLOZ_DIR/inbox/<task-id>.md (outside the repo)
set -euo pipefail
here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
force=0
case "${1:-}" in
  --drain) exec "$here/scripts/queue.sh" drain ;;   # launch queued spawns while the gates allow
  --queue) exec "$here/scripts/queue.sh" list ;;
  --force) force=1; shift ;;
esac
. "$here/scripts/lib.sh"
role=${1:-} skill=${2:-} id=${3:-} ticket=${4:-}
# Gate 0 (before budget/queue/panes): a worker only runs a real /to-tickets ticket. Exit 6. Escape: CLOZ_ANY_TICKET=1.
# The tidy profile works on the repo itself, not on a ticket: the ticket argument is optional and defaults to the skill file.
[ "$role" = tidy ] && [ $# -eq 3 ] && ticket="${CLOZ_SKILLS_DIR:-$HOME/.agents/skills}/$skill/SKILL.md" && set -- "$@" "$ticket"
[ $# -ge 4 ] || { echo "usage: cloz-spawn <profile> <skill> <task-id> <ticket-file>" >&2; exit 2; }
[ "$role" = tidy ] || "$here/scripts/ticket-check.sh" "$ticket" >&2 || exit 6
# <task-id> may be the full ticket basename ("01-adapter-x"); herdr only accepts [a-z][a-z0-9_-]{0,31}, so derive the agent name.
# Everything else (inbox, panes, Jira, status) keeps the task-id. cloz-send and cloz-decide map ids to names the same way.
agent=$(agent_name "$id")
[ "${HERDR_ENV:-}" = 1 ] || { echo "not inside herdr" >&2; exit 1; }
# Ids are unique per spawner dir (cross-project spawns share it): a record of another project's run must not be mixed with this one.
if [ -e "$CLOZ_DIR/inbox/$id.md" ] || [ -e "$CLOZ_DIR/panes/$id" ]; then
  owner=$(cat "$CLOZ_DIR/roots/$id" 2>/dev/null || true)
  if [ "$owner" != "$root" ] && { [ -n "$owner" ] || [ -n "${CLOZ_ORCH_DIR:-}" ]; }; then
    echo "task id '$id' already used in $CLOZ_DIR by ${owner:-an unknown project} (id collision): pick another id" >&2; exit 1; fi
fi
role=$1 skill=$2 id=$3 ticket=$4
# Gates: budget (exit 3) and spawn quotas (exit 5). Blocked => queue it (exit 4), unless draining (CLOZ_NO_QUEUE) or --force.
if [ "$force" = 0 ]; then
  rc=0; why=$({ "$here/scripts/budget.sh" --check >/dev/null && "$here/scripts/quota.sh" check; } 2>&1 >/dev/null) || rc=$?
  if [ $rc != 0 ]; then
    why=$(echo "$why" | tail -1)
    if [ "${CLOZ_NO_QUEUE:-0}" = 1 ]; then echo "$why" >&2; exit $rc; fi
    "$here/scripts/queue.sh" add "$root" "$role" "$skill" "$id" "$ticket" "$why"
    case $rc in 3) key="BLOCK_AT / BLOCK_PCT / BLOCK_PCT_7D";; *) key="MAX_SPAWN_HOUR / MAX_SPAWN_DAY / MAX_CONCURRENT";; esac
    notify_human "Worker $id is QUEUED: $why" "Spawn blocked by the $([ $rc = 3 ] && echo budget || echo quota) gate; it will not start by itself." \
      "wait: do other work, then cloz-spawn --drain after a worker ends or the window resets" \
      "raise: raise $key in ~/.config/cloz/budget.conf, then cloz-spawn --drain" \
      "direct: skip the worker and do the ticket directly"
    exit 4
  fi
fi
# Profile = model + tools + skills + flags. profiles/*.conf, overridden by ~/.config/cloz/profiles (edit with /profiles in clozpi).
if prof=$("$here/scripts/profiles.sh" resolve "$role" 2>/dev/null); then
  eval "$prof"; kind=$p_kind args=$p_args extra_skills=$p_skills
else
  echo "unknown profile '$role'. Available:" >&2; "$here/scripts/profiles.sh" list >&2; exit 1
fi
# pi workers load only their skills, by path. Validate BEFORE creating a pane so a typo never leaves a dead pane.
skill_flags=""
if [ "$kind" = pi ] && [ "${CLOZ_ALL_SKILLS:-0}" != 1 ]; then
  sdir="${CLOZ_SKILLS_DIR:-$HOME/.agents/skills}"
  case "$sdir" in *" "*) echo "skills dir has spaces ($sdir); set CLOZ_SKILLS_DIR to a path without spaces or CLOZ_ALL_SKILLS=1" >&2; exit 1;; esac
  # ponytail lives in the pi package dir, not in ~/.agents/skills: fall back there (CLOZ_PKG_SKILLS_DIR overrides).
  pdir="${CLOZ_PKG_SKILLS_DIR:-$HOME/.cloz-pi/agent/git/github.com/DietrichGebert/ponytail/skills}"
  for n in "$skill" cloz-worker-report $extra_skills; do
    d=$sdir; [ -f "$d/$n/SKILL.md" ] || d=$pdir
    # profile skills are mandatory: a missing one fails the spawn instead of silently starting a weaker worker
    [ -f "$d/$n/SKILL.md" ] || { echo "skill '$n' not found at $sdir/$n/SKILL.md or $pdir/$n (CLOZ_ALL_SKILLS=1 to load every skill instead)" >&2; exit 1; }
    case " $skill_flags " in *" --skill $d/$n "*) ;; *) skill_flags="$skill_flags --skill $d/$n";; esac
  done
  skill_flags=" -ns$skill_flags"
fi
# One herdr workspace per project (label = project dir name): reuse it if it exists, else create it.
# Inside it, workers live in their own "cloz-workers" tab, never in the orchestrator's tab.
wlabel=$(basename "$root")
ws=$(herdr workspace list | jq -r --arg l "$wlabel" '.result.workspaces[]|select(.label==$l)|.workspace_id' | head -1)
tab="" pane=""
if [ -z "$ws" ]; then
  created=$(herdr workspace create --cwd "$root" --label "$wlabel" --no-focus)
  ws=$(echo "$created" | jq -r '.result.workspace.workspace_id')
  tab=$(echo "$created" | jq -r '.result.root_pane.tab_id')
  pane=$(echo "$created" | jq -r '.result.root_pane.pane_id')
  herdr tab rename "$tab" cloz-workers >/dev/null 2>&1 || true
else
  tab=$(herdr tab list | jq -r --arg w "$ws" '.result.tabs[]|select(.workspace_id==$w and .label=="cloz-workers")|.tab_id' | head -1)
  if [ -z "$tab" ]; then
    tab=$(herdr tab create --workspace "$ws" --cwd "$root" --label cloz-workers --no-focus | jq -r '.result.tab.tab_id')
    pane=$(herdr pane list | jq -r --arg t "$tab" '.result.panes[]|select(.tab_id==$t)|.pane_id' | head -1)
  else
    last=$(herdr pane list | jq -r --arg t "$tab" '[.result.panes[]|select(.tab_id==$t)]|last|.pane_id')
    pane=$(herdr pane split "$last" --direction down --no-focus --cwd "$root" | jq -r '.result.pane.pane_id')
  fi
fi
# Remember the pane (await closes it even when the agent is gone) and never leave a dead pane if the spawn fails.
mkdir -p "$CLOZ_DIR/roots" "$CLOZ_DIR/done"; echo "$root" > "$CLOZ_DIR/roots/$id"; rm -f "$CLOZ_DIR/done/$id" # an old run's done marker must not hide the new report
mkdir -p "$CLOZ_DIR/panes"; echo "$pane" > "$CLOZ_DIR/panes/$id"; mkdir -p "$CLOZ_DIR/agents"; echo "$agent" > "$CLOZ_DIR/agents/$id"
spawn_ok=0
trap '[ "$spawn_ok" = 1 ] || { herdr pane close "$pane" >/dev/null 2>&1; rm -f "$CLOZ_DIR/panes/$id"; }' EXIT
[ "$kind" = claude ] && args="$args --add-dir $CLOZ_DIR" # let claude write outside the repo
args="$args$skill_flags ${CLOZ_AGENT_ARGS:-}" # optional per-spawn extra CLI args, e.g. CLOZ_AGENT_ARGS="--permission-mode acceptEdits"
slash="/$skill" report="/cloz-worker-report"
if [ "$kind" = pi ]; then
  # herdr starts the `pi` found on PATH: make this pane's shell resolve it to the cloz-pi runtime and config (see clozpi --print-env).
  herdr pane run "$pane" "$(printf 'export CLOZ_WORKER=1 CLOZ_WORKER_ID=%q CLOZ_DIR=%q; ' "$agent" "$CLOZ_DIR")""${CLOZPI_HOME:+export CLOZPI_HOME=$CLOZPI_HOME; }"'eval "$(clozpi --print-env)"' >/dev/null; sleep 1
  slash="/skill:$skill" report="/skill:cloz-worker-report" # pi exposes skills as /skill:<name>
fi
# shellcheck disable=SC2086
start_out=$(herdr agent start "$agent" --kind "$kind" --pane "$pane" -- $args 2>&1) || true # startup may report blocked
herdr agent wait "$agent" --until idle --timeout 60000 >/dev/null || { echo "worker $id (agent $agent) did not become idle in 60s. start output: $start_out" >&2; exit 1; }
herdr agent prompt "$agent" "$slash ${extra_skills:+Also apply these skills: $extra_skills. }Read $ticket. When done, write $CLOZ_DIR/inbox/$id.md per $report (need a human decision? see $report). Be terse." >/dev/null
"$here/scripts/quota.sh" record "$agent" "$role" 2>/dev/null || true
"$here/scripts/usage-log.sh" start "$id" "$role" "$skill" "$kind" 2>/dev/null || true # usage dataset (never blocks a spawn)
"$here/scripts/jira.sh" move "$id" start "cloz: worker $role/$skill started" >/dev/null 2>&1 || true # Jira mirror (no-op unless CLOZ_JIRA_PROJECT)
spawn_ok=1
echo "$id $pane"
