# Shared: per-project state lives OUTSIDE the repo (no .cloz/ in project trees).
root=$(git rev-parse --show-toplevel)
# CLOZ_ORCH_DIR (exported by the orchestrator's crew-inbox) wins: a cross-project spawn keeps ALL state under the spawner's dir.
# Guard: an explicit CLOZ_HOME (tests, tutorial sandbox) beats a CLOZ_ORCH_DIR that points outside it, so a session's orchestrator dir never receives fixtures.
[ -n "${CLOZ_HOME:-}" ] && [ -n "${CLOZ_ORCH_DIR:-}" ] && case $CLOZ_ORCH_DIR in "$CLOZ_HOME"/*) ;; *) unset CLOZ_ORCH_DIR;; esac
CLOZ_DIR="${CLOZ_ORCH_DIR:-${CLOZ_HOME:-$HOME/.local/state/cloz}/$(basename "$root")-$(printf %s "$root" | cksum | cut -d' ' -f1)}"
mkdir -p "$CLOZ_DIR/inbox"
. "$(dirname "${BASH_SOURCE[0]}")/lib/names.sh" # agent_name: task-id -> valid herdr agent name

# snap_tree -> tree id of the current working tree (tracked, dirty and untracked-not-ignored files) without touching the real index.
snap_tree() { local ix; ix=$(mktemp -u); GIT_INDEX_FILE=$ix git read-tree HEAD 2>/dev/null; GIT_INDEX_FILE=$ix git add -A >/dev/null 2>&1; GIT_INDEX_FILE=$ix git write-tree; rm -f "$ix"; }

# current_issues_dir [feature-name|path] -> prints the issues dir of the feature to work on, so commands need no argument.
# Order: explicit arg (a path, or a name under .scratch/) > $CLOZ_FEATURE > the only feature > the most recently touched one
# (newest ticket file), with a note on stderr when it had to choose. Returns 2 with a message when there is none.
current_issues_dir() {
  local want=${1:-${CLOZ_FEATURE:-}} d all=() best= bt=0 t
  if [ -n "$want" ]; then
    case $want in */*|*.md) [ -e "$want" ] && { printf %s "$want"; return 0; };; esac
    d="$root/.scratch/$want/issues"; [ -d "$d" ] && { printf %s "$d"; return 0; }
    [ -d "$want" ] && { printf %s "$want"; return 0; }
    echo "no feature '$want': expected $root/.scratch/$want/issues" >&2; return 2
  fi
  mapfile -t all < <(compgen -G "$root/.scratch/*/issues" | sort || true)
  case ${#all[@]} in
    0) echo "no .scratch/*/issues in $root: create tickets with /cloz-plan, or pass the issues dir" >&2; return 2;;
    1) printf %s "${all[0]}"; return 0;;
  esac
  for d in "${all[@]}"; do
    t=$(stat -c %Y $(ls -t "$d"/[0-9]*.md 2>/dev/null | head -1) 2>/dev/null || echo 0)
    [ "$t" -ge "$bt" ] && { bt=$t; best=$d; }
  done
  echo "feature: $(basename "$(dirname "$best")") (most recently touched of ${#all[@]}: $(for d in "${all[@]}"; do basename "$(dirname "$d")"; done | tr '\n' ' '); set another with CLOZ_FEATURE=<name> or pass its name)" >&2
  printf %s "$best"
}

# notify_human <title> <context> <opt>... -> unmistakable one-line marker plus a ready-to-use ask_user_question payload (stdout).
# Options are "label: description". The orchestrator must put this in a form in the SAME turn, never in prose.
notify_human() {
  local title=$1 ctx=$2; shift 2
  echo "NOTIFY HUMAN: $title -- ask_user_question NOW (not prose, no sleep loop)"
  printf '%s\n' "$@" | jq -Rsc --arg q "$title" --arg ctx "$ctx" \
    '{questions:[{question:($q+" — "+$ctx),header:"Blocked",multiSelect:false,options:(split("\n")|map(select(length>0))|map({label:(split(": ")[0]),description:.}))}]}'
}

# worker_gone <id> -> exit 0 only when the worker is really gone: herdr does not know its agent (looked up by the DERIVED name, so
# callers holding the raw task-id cannot misjudge it) AND its pane record is older than the start grace. cloz-spawn writes
# panes/<id> BEFORE the agent exists, and starting takes up to 60 s; without the grace a live worker was declared dead and its pane
# closed (incident 2026-12-10, 03-decide-escalation-log). CLOZ_DEAD_GRACE seconds, default 90.
worker_gone() {
  local f="$CLOZ_DIR/panes/$1"
  herdr agent get "$(agent_name "$1")" >/dev/null 2>&1 && return 1
  [ -f "$f" ] && [ $(( $(date +%s) - $(stat -c %Y "$f") )) -lt "${CLOZ_DEAD_GRACE:-90}" ] && return 1
  return 0; }

close_worker_pane() { # id -> close its pane: from the live agent, else from the pane recorded at spawn
  local p; p=$(herdr agent get "$(agent_name "$1")" 2>/dev/null | sed -n 's/.*"pane_id":"\([^"]*\)".*/\1/p') || true
  [ -n "$p" ] || p=$(cat "$CLOZ_DIR/panes/$1" 2>/dev/null || true)
  [ -n "$p" ] && { herdr pane close "$p" >/dev/null 2>&1 || true; } # a pane that is already gone must not abort callers under set -e
  rm -f "$CLOZ_DIR/panes/$1" "$CLOZ_DIR/agents/$1"; return 0; }
