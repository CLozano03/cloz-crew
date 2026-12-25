#!/usr/bin/env bash
# Runs tests/*.test.sh in parallel; prints failures only. Exit 1 on any failure.
# spawn-ready (25 s of deliberate waits) runs only with --all or when worker launching changed since $CLOZ_TEST_BASE (default develop).
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
out=$(mktemp -d); trap 'rm -rf "$out"' EXIT
skip=()
[ -x dashboard/.venv/bin/python ] || skip+=("dashboard (no dashboard/.venv)")
# cloz-finish does not run without LangGraph
[ -d scripts/lib/graph/node_modules ] || { echo "LangGraph is not installed; run: npm ci --ignore-scripts --omit=dev --prefix scripts/lib/graph"; exit 1; }
if [ "${1:-}" != --all ]; then
  # no base to compare with: run it
  if base=$(git merge-base HEAD "${CLOZ_TEST_BASE:-develop}" 2>/dev/null); then
    changed=$(git diff --name-only "$base"; git ls-files --others --exclude-standard)
    launch=$(printf '%s\n' scripts/spawn.sh scripts/lib.sh scripts/lib/agent-state.sh scripts/lib/names.sh scripts/lib/queue.mts scripts/lib/shared.mts scripts/lib/state.mts scripts/lib/spawn.mts scripts/lib/run-ts.mjs tests/spawn-ready.test.sh; grep -oE '"[a-z-]+\.sh"' scripts/lib/spawn.mts | tr -d '"' | sed 's|^|scripts/|')
    grep -qxFf <(echo "$launch") <<<"$changed" || skip+=("spawn-ready (worker launching unchanged; --all runs it)")
  fi
fi
# tripwire: the tests inherit a sentinel state dir (as from a worker's shell); anything written there fails the run
live=$out/sentinel; mkdir "$live"
export CLOZ_DIR=$live CLOZ_HOME=$live CLOZ_ORCH_DIR=$live
files=(); for f in tests/*.test.sh; do
  n=$(basename "$f" .test.sh); [[ " ${skip[*]/%/ } " == *" $n ("* ]] || files+=("$n"); done
# the graph parts go in a second wave: CPU-bound, beside everything else they pass the time limit.
# finish-graph-many goes alone in a third: it runs many tickets at once and starves the other parts.
for wave in rest graph many; do printf '%s\n' "${files[@]}" | awk -v w="$wave" '(/^finish-graph-many$/ ? "many" : /^finish-graph/ ? "graph" : "rest") == w' | OUT=$out xargs -r -P "$(nproc)" -I{} bash -c 'timeout 200 bash "tests/$1.test.sh" >"$OUT/$1" 2>&1 || echo "exit $?" >"$OUT/$1.rc"' _ {}; done
failed=0; for n in "${files[@]}"; do [ -e "$out/$n.rc" ] || continue
  failed=$((failed+1)); echo "FAIL $n ($(cat "$out/$n.rc"))"; grep '^FAIL' "$out/$n" || tail -5 "$out/$n"; done
leaked=$(cd "$live" && find . ! -type d)
[ -z "$leaked" ] || { echo "FAIL a test wrote to the inherited state dir (source tests/env.sh in it):"; head <<<"$leaked"; }
for s in "${skip[@]}"; do echo "skipped $s"; done
echo "$((${#files[@]}-failed))/${#files[@]} test files passed"; [ $failed = 0 ] && [ -z "$leaked" ]
