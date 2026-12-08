# Shared: per-project state lives OUTSIDE the repo (no .cloz/ in project trees).
root=$(git rev-parse --show-toplevel)
CLOZ_DIR="${CLOZ_HOME:-$HOME/.local/state/cloz}/$(basename "$root")-$(printf %s "$root" | cksum | cut -d' ' -f1)"
mkdir -p "$CLOZ_DIR/inbox"
