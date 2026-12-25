#!/usr/bin/env bash
# cloz-doctor's LangGraph check, on a copy of scripts/ with and without its packages. Run: tests/doctor.test.sh
set -uo pipefail
R=$(cd "$(dirname "$0")/.." && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
. "$R/tests/env.sh"; export HOME=$T/h; fail=0; mkdir -p "$HOME" "$T/repo"
cp -r "$R/scripts" "$T/repo/"; rm -rf "$T/repo/scripts/lib/graph/node_modules"
# the rest of doctor fails on this bare copy: only the LangGraph line is looked at
line() { bash "$T/repo/scripts/doctor.sh" 2>/dev/null | grep LangGraph; }
ok() { if [[ $out == $2 ]]; then echo "ok   $1"; else echo "FAIL $1"; echo "     out=$out"; fail=1; fi; }
out=$(line); ok "missing: FAIL with the command that fixes it" "FAIL  LangGraph*npm ci --ignore-scripts --omit=dev --prefix $T/repo/scripts/lib/graph"
ln -s "$R/scripts/lib/graph/node_modules" "$T/repo/scripts/lib/graph/node_modules"
out=$(line); ok "installed: ok" "ok    LangGraph"
exit $fail
