# Shared setup of tests/status*.test.sh (sourced, not a test).
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home; mkdir -p "$CLOZ_HOME"; unset HERDR_ENV; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cd "$T" && git init -q repo && cd repo
. "$S/lib.sh"
tk() { printf '# %s: t\n\n**Blocked by:** %s\n\n**Status:** ready-for-agent\n' "$1" "$2" > "$I/$1-x.md"; }
own() { mkdir -p "$CLOZ_DIR/tickets"; realpath "$I/$2"-*.md > "$CLOZ_DIR/tickets/$1"; }   # what cloz-spawn records
