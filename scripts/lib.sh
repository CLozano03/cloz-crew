# Shared: per-project state lives OUTSIDE the repo (no .cloz/ in project trees).
root=$(git rev-parse --show-toplevel)
# CLOZ_ORCH_DIR (exported by the orchestrator's crew-inbox) wins: a cross-project spawn keeps ALL state under the spawner's dir.
# Guard: an explicit CLOZ_HOME (tests, tutorial sandbox) beats a CLOZ_ORCH_DIR that points outside it, so a session's orchestrator dir never receives fixtures.
[ -n "${CLOZ_HOME:-}" ] && [ -n "${CLOZ_ORCH_DIR:-}" ] && case $CLOZ_ORCH_DIR in "$CLOZ_HOME"/*) ;; *) unset CLOZ_ORCH_DIR;; esac
# A session copy (session.sh) shares the state of its main checkout.
key=$(cat "$(git rev-parse --git-path cloz-copy 2>/dev/null)" 2>/dev/null) || key=$root
CLOZ_DIR="${CLOZ_ORCH_DIR:-${CLOZ_HOME:-$HOME/.local/state/cloz}/$(basename "$key")-$(printf %s "$key" | cksum | cut -d' ' -f1)}"
mkdir -p "$CLOZ_DIR/inbox"
. "$(dirname "${BASH_SOURCE[0]}")/lib/agent-state.sh" # worker_gone, agent_state (also sources names.sh)
. "$(dirname "${BASH_SOURCE[0]}")/lib/names.sh" # agent_name: task-id -> valid herdr agent name

# base_branch -> where work lands: CLOZ_BASE_BRANCH, else develop, origin/HEAD, main, master, current.
base_branch() {
  [ -n "${CLOZ_BASE_BRANCH:-}" ] && { echo "$CLOZ_BASE_BRANCH"; return; }
  local b; for b in develop "$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||')" main master; do
    [ -n "$b" ] && git show-ref --verify -q "refs/heads/$b" && { echo "$b"; return; }; done
  git rev-parse --abbrev-ref HEAD; }

# snap_tree -> tree id of the current working tree (tracked, dirty and untracked-not-ignored files) without touching the real index.
snap_tree() { local ix; ix=$(mktemp -u); GIT_INDEX_FILE=$ix git read-tree HEAD 2>/dev/null; GIT_INDEX_FILE=$ix git add -A >/dev/null 2>&1; GIT_INDEX_FILE=$ix git write-tree; rm -f "$ix"; }

# The ticket a review id reviews; any other id as is. A ticket may be named "*-review" too, so the slug alone never decides:
# a review was launched with something else than issues/<id>.md (spawn.sh records it in tickets/), or finish.sh wrote its
# brief (queued, or in flight from before). With neither, only an id that no ticket file is named after is a review.
reviewed() { # task-id
  local t; t=$(cat "$CLOZ_DIR/tickets/$1" 2>/dev/null) || t=""
  if [[ $1 == *-review && $t != */issues/"$1".md ]] && { [ -n "$t" ] || [ -f "$CLOZ_DIR/briefs/$1.md" ] || ! compgen -G "$root/.scratch/*/issues/$1.md" >/dev/null; }; then echo "${1%-review}"
  else echo "$1"; fi; }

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
    0) echo "no .scratch/*/issues in $root: create tickets with /skill:cloz-plan, or pass the issues dir" >&2; return 2;;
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
  bash "$(dirname "${BASH_SOURCE[0]}")/lib/alert.sh" "$title" "needs you" || true
  echo "NOTIFY HUMAN: $title -- ask_user_question NOW (not prose, no sleep loop)"
  printf '%s\n' "$@" | jq -Rsc --arg q "$title" --arg ctx "$ctx" \
    '{questions:[{question:($q+" — "+$ctx),header:"Blocked",multiSelect:false,options:(split("\n")|map(select(length>0))|map({label:(split(": ")[0]),description:.}))}]}'
}

close_worker_pane() { # id -> close its pane: from the live agent, else from the pane recorded at spawn
  local p; p=$(herdr agent get "$(agent_name "$1")" 2>/dev/null | sed -n 's/.*"pane_id":"\([^"]*\)".*/\1/p') || true
  [ -n "$p" ] || p=$(cat "$CLOZ_DIR/panes/$1" 2>/dev/null || true)
  # Detached: the human may be reading this pane. Close only after it has been unfocused CLOZ_FOCUS_GRACE s in a row; a gone pane ends the loop.
  [ -n "$p" ] && { ( g=${CLOZ_FOCUS_GRACE:-10}; n=0
      while [ "$n" -lt "$g" ]; do
        o=$(herdr pane get "$p" 2>/dev/null) || exit 0
        case $o in *'"focused":true'*) n=0 ;; *) n=$((n+1)) ;; esac
        sleep 1
      done
      herdr pane close "$p" >/dev/null 2>&1 ) >/dev/null 2>&1 </dev/null & } || true
  rm -f "$CLOZ_DIR/panes/$1" "$CLOZ_DIR/agents/$1"; return 0; }
