#!/usr/bin/env bash
# spawn.sh [--force] [--workspace <label>] <role> <skill> <task-id> <ticket-file> -> launches a worker in a new herdr pane.
# Worker is bound to ONE skill + ONE ticket; it answers via $CLOZ_DIR/inbox/<task-id>.md (outside the repo)
set -euo pipefail
here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
force=0
case "${1:-}" in
  --drain) exec "$here/scripts/queue.sh" drain ;;   # launch queued spawns while the gates allow
  --queue) exec "$here/scripts/queue.sh" list ;;
  --force) force=1; shift ;;
esac
# --workspace <label>: run the worker in that existing herdr workspace (created if missing) instead of the repo's own.
if [ "${1:-}" = --workspace ]; then CLOZ_WORKSPACE=${2:?--workspace needs a label}; export CLOZ_WORKSPACE; shift 2; fi
. "$here/scripts/lib.sh"
role=${1:-} skill=${2:-} id=${3:-} ticket=${4:-}
# Gate 0 (before budget/queue/panes): a worker only runs a real /to-tickets ticket. Exit 6. Escape: CLOZ_ANY_TICKET=1.
# The tidy profile works on the repo itself, not on a ticket: the ticket argument is optional and defaults to the skill file.
[ "$role" = tidy ] && [ $# -eq 3 ] && ticket="${CLOZ_SKILLS_DIR:-$HOME/.agents/skills}/$skill/SKILL.md" && set -- "$@" "$ticket"
[ $# -ge 4 ] || { echo "usage: cloz-spawn <profile> <skill> <task-id> <ticket-file>" >&2; exit 2; }
# explore takes a free-form brief (orchestrator research), not a ticket.
case $role in tidy|explore) ;; *) false;; esac || "$here/scripts/ticket-check.sh" "$ticket" >&2 || exit 6
# <task-id> may be the full ticket basename ("01-adapter-x"); herdr only accepts [a-z][a-z0-9_-]{0,31}, so derive the agent name.
# Everything else (inbox, panes, Jira, status) keeps the task-id. cloz-send and cloz-decide map ids to names the same way.
agent=$(agent_name "$role-$id") # <profile>-<id>: the title says what kind of worker it is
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
    notify_human "Worker $id is QUEUED: $why" "Spawn blocked by the $([ $rc = 3 ] && echo budget || echo quota) gate; an open orchestrator launches it when the gate allows." \
      "wait: do other work, it starts by itself after a worker ends or the window resets" \
      "raise: raise $key in ~/.config/cloz/budget.conf; it starts within 5 minutes" \
      "direct: skip the worker, delete ${CLOZ_HOME:-$HOME/.local/state/cloz}/queue/*-$id.json and do the ticket directly"
    exit 4
  fi
fi
# Profile = model + tools + skills + flags. profiles/*.conf, overridden by ~/.config/cloz/profiles (edit with /profiles in clozpi).
prc=0; prof=$("$here/scripts/profiles.sh" resolve "$role" 2>&1) || prc=$?
if [ $prc = 3 ]; then echo "$prof" >&2; exit 1 # invalid profile (e.g. unknown DENY name)
elif [ $prc = 0 ]; then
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
  pdir="${CLOZ_PKG_SKILLS_DIR:-${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}/npm/node_modules/@dietrichgebert/ponytail/skills}"
  for n in "$skill" cloz-worker-report $extra_skills; do
    d=$sdir; [ -f "$d/$n/SKILL.md" ] || d=$pdir
    # profile skills are mandatory: a missing one fails the spawn instead of silently starting a weaker worker
    [ -f "$d/$n/SKILL.md" ] || { echo "skill '$n' not found at $sdir/$n/SKILL.md or $pdir/$n (CLOZ_ALL_SKILLS=1 to load every skill instead)" >&2; exit 1; }
    case " $skill_flags " in *" --skill $d/$n "*) ;; *) skill_flags="$skill_flags --skill $d/$n";; esac
  done
  skill_flags=" -ns$skill_flags"
fi
# Worktree per worker (scripts/wt.sh): a worker that can edit runs on its own branch of feat/<feature>, so the policy gate sees only ITS
# diff. Feature = the ticket's .scratch/<feature>/ dir; no such ticket (tidy, explore, CLOZ_ANY_TICKET briefs) = the main checkout.
ro=0; case ",$p_tools," in *,edit,*) ;; *) ro=1;; esac # profile without the edit tool: guard limits its writes to notes/reports
wt=""; tk=$(realpath "$ticket" 2>/dev/null || echo "$ticket")
if { [ "$kind" != pi ] || [ $ro = 0 ]; } && [ "${CLOZ_NO_WT:-0}" != 1 ] && [[ $tk == */.scratch/*/issues/* ]]; then
  feature=${tk#*/.scratch/}; feature=${feature%%/*}; ticket=$tk # .scratch is untracked: the worker reads it by absolute path
  wt=$("$here/scripts/wt.sh" new "$feature" "$id") || { echo "could not create worktree for $id" >&2; exit 1; }
fi
# No worktree: remember the tree as it is now so policy-check.sh does not blame the worker for earlier WIP.
rm -f "$CLOZ_DIR/base-$id"; [ -n "$wt" ] || (cd "$root" && snap_tree > "$CLOZ_DIR/base-$id") 2>/dev/null || rm -f "$CLOZ_DIR/base-$id"
# Placement (workspace per project, tab worker-<profile>, pane cap) is deterministic: scripts/place.sh.
pane=$("$here/scripts/place.sh" "$root" "$role" "${CLOZ_WORKSPACE:-}") || { echo "could not place worker $id in herdr" >&2; exit 1; }
# A previous run's report must never pass for this one's (it would close the live pane): archive it now that nothing can refuse
# or queue the spawn; a failed spawn puts it back.
arch=$CLOZ_DIR/archive/$id.$(date +%s%N); spawn_ok=0
trap '[ "$spawn_ok" = 1 ] || { herdr pane close "$pane" >/dev/null 2>&1 || true; rm -f "$CLOZ_DIR/panes/$id" "$CLOZ_DIR/agents/$id" "$CLOZ_DIR/orchs/$id" "${ready:-}"
  [ ! -e "$arch.md" ] || mv -n "$arch.md" "$CLOZ_DIR/inbox/$id.md"; [ ! -e "$arch.done" ] || mv -n "$arch.done" "$CLOZ_DIR/done/$id"; }' EXIT
mkdir -p "$CLOZ_DIR/archive"
[ ! -e "$CLOZ_DIR/inbox/$id.md" ] || mv "$CLOZ_DIR/inbox/$id.md" "$arch.md"
[ ! -e "$CLOZ_DIR/done/$id" ] || mv "$CLOZ_DIR/done/$id" "$arch.done"
# Remember the pane (await closes it even when the agent is gone) and never leave a dead pane if the spawn fails.
mkdir -p "$CLOZ_DIR/tickets"; echo "$tk" > "$CLOZ_DIR/tickets/$id" # proves whose a short id is (lib/agent-state.sh owns)
mkdir -p "$CLOZ_DIR/roots" "$CLOZ_DIR/done"; echo "$root" > "$CLOZ_DIR/roots/$id"
mkdir -p "$CLOZ_DIR/panes"; echo "$pane" > "$CLOZ_DIR/panes/$id"; mkdir -p "$CLOZ_DIR/agents"; echo "$agent" > "$CLOZ_DIR/agents/$id"
mkdir -p "$CLOZ_DIR/orchs"; echo "${HERDR_PANE_ID:-}" > "$CLOZ_DIR/orchs/$id" # orchestrator pane: only its crew-inbox gets the report
[ "$kind" = claude ] && args="$args --add-dir $CLOZ_DIR" # let claude write outside the repo
args="$args$skill_flags ${CLOZ_AGENT_ARGS:-}" # optional per-spawn extra CLI args, e.g. CLOZ_AGENT_ARGS="--permission-mode acceptEdits"
slash="/$skill" report="/cloz-worker-report"
# Memory cap: the pane shell moves into its own scope, so a runaway process dies alone instead of exhausting WSL and taking every
# session down with it. crew-inbox reads the recorded memory.events and tells the orchestrator. No user systemd = no cap.
mkdir -p "$CLOZ_DIR/cgroup"; rm -f "$CLOZ_DIR/cgroup/$id"
cap="systemd-run --user --scope -q --unit=cloz-w-$agent-\$\$ -p MemoryMax=$(printf %q "${CLOZ_WORKER_MEM:-8G}") -p MemorySwapMax=0 -p OOMPolicy=continue"
herdr pane run "$pane" "systemd-run --user --scope -q true 2>/dev/null && exec $cap -- \"\$SHELL\"" >/dev/null
herdr pane run "$pane" "sed -n 's|^0::\\(.*/cloz-w-.*\\)|/sys/fs/cgroup\\1/memory.events|p' /proc/self/cgroup > $(printf %q "$CLOZ_DIR/cgroup/$id")" >/dev/null
[ -z "$wt" ] || herdr pane run "$pane" "cd $(printf %q "$wt")" >/dev/null
if [ "$kind" = pi ]; then
  # Ready signal: outside panes/ (every file there is a worker) and unique per spawn, so an earlier run's touch never counts.
  mkdir -p "$CLOZ_DIR/ready"; ready=$CLOZ_DIR/ready/$id.$$; rm -f "$ready"
  # herdr starts the `pi` found on PATH: make this pane's shell resolve it to the cloz-pi runtime and config (see clozpi --print-env).
  herdr pane run "$pane" "$(printf 'export CLOZ_WORKER=1 CLOZ_READONLY=%q CLOZ_DENY=%q CLOZ_WORKER_ID=%q CLOZ_DIR=%q; ' "$ro" "$p_deny" "$agent" "$CLOZ_DIR")""${CLOZPI_HOME:+export CLOZPI_HOME=$CLOZPI_HOME; }"'cloz_env=$(clozpi --print-env) && eval "$cloz_env" && touch '"$(printf %q "$ready")" >/dev/null
  # wait for the pane shell to finish the exports (instead of a blind sleep 1): else agent start would run the wrong `pi`
  # 30 s: a slow shell start (rc files, version managers, clozpi --print-env) passes the old 5 s; only a broken pane waits it out.
  wait_s=${CLOZ_READY_TIMEOUT:-30}
  # Capped below the start grace (lib/agent-state.sh): no agent exists yet, so a longer wait would get a live spawn declared dead.
  max_s=$(( ${CLOZ_DEAD_GRACE:-90} - 30 ))
  [ "$max_s" -ge 1 ] || max_s=30 # a grace of 30 or less leaves no room below it: wait anyway, the touch below keeps the spawn alive
  [ "$wait_s" -le "$max_s" ] || wait_s=$max_s
  for i in $(seq $((wait_s * 10))); do [ -e "$ready" ] && break; [ $((i % 10)) != 0 ] || touch "$CLOZ_DIR/panes/$id"; sleep 0.1; done
  [ -e "$ready" ] || { echo "worker $id not spawned: pane $pane not ready after ${wait_s}s (shell slow or 'clozpi --print-env' failed; CLOZ_READY_TIMEOUT=<s> to wait longer, max ${max_s}s)" >&2; exit 1; }
  rm -f "$ready"
  touch "$CLOZ_DIR/panes/$id" # restart the start grace: agent start still has to happen
  slash="/skill:$skill" report="/skill:cloz-worker-report" # pi exposes skills as /skill:<name>
fi
# A previous run of this id leaves a `done` agent with the same name (herdr has no agent close): free the name by renaming it, else wait never sees idle.
herdr agent get "$agent" >/dev/null 2>&1 && herdr agent rename "$agent" "old$(date +%s)" >/dev/null 2>&1
# shellcheck disable=SC2086
start_out=$(herdr agent start "$agent" --kind "$kind" --pane "$pane" -- $args 2>&1) || true # startup may report blocked
herdr agent wait "$agent" --until idle --timeout 60000 >/dev/null || { echo "worker $id (agent $agent) did not become idle in 60s. start output: $start_out" >&2; exit 1; }
# pi reports idle while its startup (update notices, extensions) still swallows input: wait for interactive_ready, send the prompt and confirm
# the agent started working (else the prompt was lost: resend, up to 3 times).
for _ in $(seq 100); do [ "$(herdr agent get "$agent" 2>/dev/null | jq -r '.result.agent.interactive_ready')" = true ] && break; sleep 0.1; done
msg="$slash ${extra_skills:+Also apply these skills: $extra_skills. }Read $ticket. When done, write $CLOZ_DIR/inbox/$id.md per $report (need a human decision? see $report). Be terse."
for try in 1 2 3; do
  herdr agent prompt "$agent" "$msg" >/dev/null
  for _ in $(seq 100); do [ "$(herdr agent get "$agent" 2>/dev/null | jq -r '.result.agent.agent_status')" != idle ] && break 2; sleep 0.1; done
  [ "$try" = 3 ] && { echo "worker $id (agent $agent) never started working after 3 prompts" >&2; exit 1; }
done
"$here/scripts/quota.sh" record "$agent" "$role" 2>/dev/null || true
"$here/scripts/usage-log.sh" start "$id" "$role" "$skill" "$kind" 2>/dev/null || true # usage dataset (never blocks a spawn)
"$here/scripts/jira.sh" move "$id" start "cloz: worker $role/$skill started" >/dev/null 2>&1 || true # Jira mirror (no-op unless CLOZ_JIRA_PROJECT)
spawn_ok=1
# Launched by hand (--force, or after a limit was raised) while still queued: drop the entry, or a drain would launch it twice.
for q in "${CLOZ_HOME:-$HOME/.local/state/cloz}"/queue/*-"$id".json; do
  jq -e --arg i "$id" --arg r "$root" '.id==$i and .root==$r' "$q" >/dev/null 2>&1 && rm -f "$q" || true
done
"$here/scripts/emit.sh" worker.started id="$id" agent="$agent" profile="$role" skill="$skill" kind="$kind" model="$(sed -n 's/.*--model \([^ ]*\).*/\1/p' <<<"$p_args")" \
  ticket="$ticket" feature="${feature:-}" worktree="$wt" branch="${wt:+$(git -C "$wt" rev-parse --abbrev-ref HEAD 2>/dev/null)}" pane="$pane" # dashboard event log (best effort)
echo "$id $pane"
