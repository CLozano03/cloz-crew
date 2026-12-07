# Shared: per-project state lives OUTSIDE the repo (no .sdd/ in project trees).
root=$(git rev-parse --show-toplevel)
SDD_DIR="${SDD_HOME:-$HOME/.local/state/sdd}/$(basename "$root")-$(printf %s "$root" | cksum | cut -d' ' -f1)"
mkdir -p "$SDD_DIR/inbox" "$SDD_DIR/questions"
