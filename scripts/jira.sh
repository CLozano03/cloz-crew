#!/usr/bin/env bash
# jira.sh -> mirror tickets into Jira with jira-cli. Best effort: NEVER blocks the flow (always exit 0 unless misused).
# Source of truth stays the ticket files; Jira is the human-facing mirror. Workers never call this.
#   jira.sh epic <feature> [summary]          create the epic for a feature (idempotent)
#   jira.sh sync <feature> <ticket-file>...   one Task per ticket under the feature epic, assigned to you (idempotent)
#   jira.sh move <task-id> <start|review|done|state> [comment]   transition (+ optional one-line comment)
#   jira.sh comment <task-id> <text>
#   jira.sh sprint <task-id>                  add the issue to the active sprint, once; prints "(sprint N)" or "(no sprint: why)". sync does it for every Task (also retries old ones)
# <task-id> may also be a short alias (NN, tNN) for the ticket NN-*; spawn/finish use the full basename.
#   jira.sh key <task-id>                     print the Jira key (empty if none)
# Enabled only when CLOZ_JIRA_PROJECT is set (set it in ~/.config/cloz/jira.conf, shell syntax, or your shell). Settings (defaults for SCRUM, Spanish UI):
#   CLOZ_JIRA_PROJECT   project key   CLOZ_JIRA_PROJECT_TYPE next-gen|classic (team-managed = next-gen)
#          CLOZ_JIRA_ASSIGNEE  default: jira me
#   CLOZ_JIRA_EPIC_TYPE  default Epic      CLOZ_JIRA_TASK_TYPE default Tarea
#   CLOZ_JIRA_S_START  "En curso"   CLOZ_JIRA_S_REVIEW "In Review"   CLOZ_JIRA_S_DONE "Listo"  (transition names, not status names)
# Key map lives in the state dir ($CLOZ_DIR/jira.tsv: <id>\t<key>), never in the repo.
set -uo pipefail
. "$(dirname "$(readlink -f "$0")")/lib.sh"
[ -f "$HOME/.config/cloz/jira.conf" ] && . "$HOME/.config/cloz/jira.conf"
proj=${CLOZ_JIRA_PROJECT:-}
[ -n "$proj" ] || exit 0                                   # not configured: silent no-op
# Team-managed (next-gen) projects need `project.type: next-gen` in the jira-cli config for -P parent to work; classic needs the opposite.
# Set CLOZ_JIRA_PROJECT_TYPE=next-gen|classic in jira.conf; we use a private copy so your ~/.config/.jira stays untouched.
if [ -n "${CLOZ_JIRA_PROJECT_TYPE:-}" ] && [ -f "$HOME/.config/.jira/.config.yml" ]; then
  sed "s/^\( *type:\) *\(classic\|next-gen\)/\1 $CLOZ_JIRA_PROJECT_TYPE/" "$HOME/.config/.jira/.config.yml" > "$CLOZ_DIR/jira-config.yml"
  chmod 600 "$CLOZ_DIR/jira-config.yml"; export JIRA_CONFIG_FILE="$CLOZ_DIR/jira-config.yml"
fi
command -v jira >/dev/null || { echo "jira: jira-cli not found, skipped" >&2; exit 0; }
map="$CLOZ_DIR/jira.tsv"; touch "$map"
epic_type=${CLOZ_JIRA_EPIC_TYPE:-Epic} task_type=${CLOZ_JIRA_TASK_TYPE:-Tarea}
s_start=${CLOZ_JIRA_S_START:-En curso} s_review=${CLOZ_JIRA_S_REVIEW:-In Review} s_done=${CLOZ_JIRA_S_DONE:-Listo}
me=${CLOZ_JIRA_ASSIGNEE:-}
need_me() { [ -n "$me" ] || me=$(jira me 2>/dev/null | head -1); }  # lazy: one network call only when assigning
warn() { echo "jira: $*" >&2; }
# Exact id first; else a short alias (NN, tNN, t01; workers may be spawned as t01) means the ticket cloz-spawn recorded for it,
# never just any NN-* in the map (that could be another feature's). <id>-review resolves like <id>.
getkey() { local k; k=$(awk -F'\t' -v k="$1" '$1==k{print $2; exit}' "$map"); [ -n "$k" ] && { echo "$k"; return; }
  local o; o=$(reviewed "$1"); [ "$o" = "$1" ] || { getkey "$o"; return; }
  local t; t=$(ticket_of "$1"); [ -n "$t" ] || return 0
  awk -F'\t' -v k="$(basename "$t" .md)" '$1==k{print $2; exit}' "$map"; }
putkey() { printf '%s\t%s\n' "$1" "$2" >> "$map"; }
# jira-cli prints "... https://x/browse/SCRUM-12" on create: take the last KEY-N.
parsekey() { grep -oE "$proj-[0-9]+" | tail -1; }

# Under CLOZ_ONCE (set by cloz-finish) a send already noted is not repeated; a failed one is not noted. A kill between the send and
# the note still repeats it (measured in tests/finish-graph-sends.test.sh).
once() {
  local mark=${CLOZ_ONCE:+$CLOZ_ONCE.$(printf '%s\0' "$@" | cksum | tr ' ' -)}
  [ -n "$mark" ] && [ -e "$mark" ] && return 0
  "$@" >/dev/null 2>&1 || return 1
  [ -z "$mark" ] || : > "$mark"; }

cmd=${1:-}; shift || true
case "$cmd" in
  epic)
    f=$1 summary=${2:-$1}
    k=$(getkey "epic:$f"); [ -n "$k" ] && { echo "$k"; exit 0; }
    need_me
    k=$(jira issue create -p"$proj" -t"$epic_type" -s"$summary" -a"$me" -lcloz --no-input 2>&1 | parsekey) || true
    [ -n "$k" ] || { warn "could not create epic for '$f'"; exit 0; }
    putkey "epic:$f" "$k"; echo "$k" ;;
  sync)
    f=$1; shift
    ek=$("$0" epic "$f")                                   # idempotent; may be empty if Jira failed
    for t in "$@"; do
      id=$(basename "$t" .md); k=$(awk -F'\t' -v k="$id" '$1==k{print $2; exit}' "$map")
      [ -n "$k" ] && { echo "$id $k $("$0" sprint "$id")"; continue; }   # existing: retries the sprint if it was never recorded
      need_me
      title=$(sed -n 's/^# *//p' "$t" | head -1); title=${title:-$id}
      parent=(); [ -n "$ek" ] && parent=(-P"$ek")
      # Description = a pointer, not the ticket body: the file stays the source of truth.
      k=$(jira issue create -p"$proj" -t"$task_type" -s"$title" -a"$me" -lcloz "${parent[@]}" \
            -b"cloz ticket: $t (task-id: $id)" --no-input 2>&1 | parsekey) || true
      [ -n "$k" ] || { warn "could not create issue for $id"; continue; }
      putkey "$id" "$k"; echo "$id $k $("$0" sprint "$id")"
    done ;;
  sprint) # prints "(sprint <N>)" or "(no sprint: <why>)" so sync leaves a trace; the sprint is recorded in jira.tsv as sprint:<id>
    id=$1; k=$(getkey "$id"); [ -n "$k" ] || exit 0
    done_sp=$(awk -F'\t' -v k="sprint:$id" '$1==k{print $2; exit}' "$map"); [ -n "$done_sp" ] && { echo "(sprint $done_sp)"; exit 0; }
    sp=${CLOZ_JIRA_SPRINT:-active}; [ "$sp" = off ] && { echo "(no sprint: CLOZ_JIRA_SPRINT=off)"; exit 0; }
    [ "$sp" = active ] && sp=$(jira sprint list -p"$proj" --state active --table --plain --no-headers 2>/dev/null | awk -F'\t' 'NR==1{print $1}')
    [ -n "$sp" ] || { warn "no active sprint found, $k left in the backlog"; echo "(no sprint: none active)"; exit 0; }
    if jira sprint add "$sp" "$k" >/dev/null 2>&1; then putkey "sprint:$id" "$sp"; echo "(sprint $sp)"
    else warn "could not add $k to sprint $sp"; echo "(no sprint: add failed)"; fi ;;
  move)
    id=$1 st=$2 c=${3:-}; k=$(getkey "$id"); [ -n "$k" ] || exit 0
    case "$st" in start) st=$s_start;; review) st=$s_review;; done) st=$s_done;; esac
    args=("$k" "$st"); [ -n "$c" ] && args+=(--comment "$c")
    once jira issue move "${args[@]}" || warn "could not move $k to '$st'" ;;
  comment)
    id=$1; k=$(getkey "$id"); [ -n "$k" ] || exit 0
    once jira issue comment add "$k" "$2" --no-input || warn "could not comment on $k" ;;
  key) getkey "$1" ;;
  *) echo "usage: cloz-jira epic|sync|move|comment|key ..." >&2; exit 2 ;;
esac
exit 0
