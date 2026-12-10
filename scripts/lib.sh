# Shared: per-project state lives OUTSIDE the repo (no .cloz/ in project trees).
root=$(git rev-parse --show-toplevel)
CLOZ_DIR="${CLOZ_HOME:-$HOME/.local/state/cloz}/$(basename "$root")-$(printf %s "$root" | cksum | cut -d' ' -f1)"
mkdir -p "$CLOZ_DIR/inbox"

# notify_human <title> <context> <opt>... -> unmistakable one-line marker plus a ready-to-use ask_user_question payload (stdout).
# Options are "label: description". The orchestrator must put this in a form in the SAME turn, never in prose.
notify_human() {
  local title=$1 ctx=$2; shift 2
  echo "NOTIFY HUMAN: $title -- ask_user_question NOW (not prose, no sleep loop)"
  printf '%s\n' "$@" | jq -Rsc --arg q "$title" --arg ctx "$ctx" \
    '{questions:[{question:($q+" — "+$ctx),header:"Blocked",multiSelect:false,options:(split("\n")|map(select(length>0))|map({label:(split(": ")[0]),description:.}))}]}'
}

close_worker_pane() { # id -> close its pane: from the live agent, else from the pane recorded at spawn
  local p; p=$(herdr agent get "$1" 2>/dev/null | sed -n 's/.*"pane_id":"\([^"]*\)".*/\1/p') || true
  [ -n "$p" ] || p=$(cat "$CLOZ_DIR/panes/$1" 2>/dev/null || true)
  [ -n "$p" ] && herdr pane close "$p" >/dev/null 2>&1; rm -f "$CLOZ_DIR/panes/$1"; return 0; }
