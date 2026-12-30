#!/usr/bin/env bash
# Runs tests/*.test.sh in parallel; prints failures only. Exit 1 on any failure.
# Since $CLOZ_TEST_BASE (default develop): spawn-ready (25 s of deliberate waits) runs only when worker launching changed, finish-graph-*
# only when something they depend on changed. --all runs everything; --list prints what would run and runs nothing.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
out=$(mktemp -d); trap 'rm -rf "$out"' EXIT
skip=(); all=; list=
for a; do case $a in --all) all=1 ;; --list) list=1 ;; *) echo "usage: tests/run.sh [--all] [--list]" >&2; exit 2 ;; esac; done
# Everything the graph tests run, one file per line: from finish.sh and the tests, every script or module of the repo whose file name
# a listed file mentions outside comment lines (too many rather than too few), transitively. Fails on a file it cannot read, or when finish.sh leads nowhere (an empty list).
graph_deps() {
  local repo f code refs queue=(scripts/finish.sh tests/finish-graph*); local -A seen=()
  # $changed too: a deleted dependency is still a name to find
  repo=$(git ls-files -co --exclude-standard -- scripts pi tests && echo "$changed") || return 1
  while [ ${#queue[@]} -gt 0 ]; do
    f=${queue[0]}; queue=("${queue[@]:1}")
    [ -n "$f" ] && [ -z "${seen[$f]:-}" ] || continue
    seen[$f]=1; echo "$f"
    grep -qxF "$f" <<<"$changed" && continue # it runs them anyway, and may be gone
    code=$(cat "$f") || return 1
    refs=$(grep -vE '^\s*(#|//|\*( |$))' <<<"$code" | grep -oE '[A-Za-z0-9_.-]+\.(sh|mts|mjs|ts|js|py|json|html)\b')
    mapfile -t -O ${#queue[@]} queue < <(awk -F/ 'NR==FNR { r[$0]; next } $NF in r' <(echo "$refs") <(echo "$repo"))
    [ $f != scripts/finish.sh ] || [ ${#queue[@]} -gt $(compgen -G 'tests/finish-graph*' | wc -l) ] || return 1
  done
}
# cloz-finish does not run without LangGraph
[ -n "$list" ] || [ -d scripts/lib/graph/node_modules ] || { echo "LangGraph is not installed; run: npm ci --ignore-scripts --omit=dev --prefix scripts/lib/graph"; exit 1; }
if [ -z "$all" ]; then
  # no base to compare with: run it
  if base=$(git merge-base HEAD "${CLOZ_TEST_BASE:-develop}" 2>/dev/null); then
    # --no-renames: the old name of a moved file counts too. A git that fails skips nothing.
    if changed=$(git -c core.quotePath=false diff --no-renames --name-only "$base" && git -c core.quotePath=false ls-files --others --exclude-standard); then
    launch=$(printf '%s\n' scripts/spawn.sh scripts/lib.sh scripts/lib/agent-state.sh scripts/lib/names.sh scripts/lib/queue.mts scripts/lib/shared.mts scripts/lib/state.mts scripts/lib/spawn.mts scripts/lib/run-ts.mjs tests/spawn-ready.test.sh; grep -oE '"[a-z-]+\.sh"' scripts/lib/spawn.mts | tr -d '"' | sed 's|^|scripts/|')
    grep -qxFf <(echo "$launch") <<<"$changed" || skip+=("spawn-ready (worker launching unchanged; --all runs it)")
    # beside the files found: the graph and its lock file, what the tests copy whole (rules, profiles) and this runner
    if deps=$(graph_deps) && ! grep -qE '^(scripts/lib/graph/|rules/|profiles/|tests/run\.sh$)' <<<"$changed" \
      && ! grep -qxFf <(echo "$deps") <<<"$changed"; then
      for f in tests/finish-graph*.test.sh; do skip+=("$(basename "$f" .test.sh) (nothing cloz-finish depends on changed since the base; --all runs it)"); done
    fi
    fi
  fi
fi
# tripwire: the tests inherit a sentinel state dir (as from a worker's shell); anything written there fails the run
live=$out/sentinel; mkdir "$live"
export CLOZ_DIR=$live CLOZ_HOME=$live CLOZ_ORCH_DIR=$live
files=(); for f in tests/*.test.sh; do
  n=$(basename "$f" .test.sh); [[ " ${skip[*]/%/ } " == *" $n ("* ]] || files+=("$n"); done
if [ -n "$list" ]; then printf '%s\n' "${files[@]}"; for s in "${skip[@]}"; do echo "skipped $s"; done; exit; fi
# the graph parts go in a second wave: CPU-bound, beside everything else they pass the time limit.
# finish-graph-many goes alone in a third: it runs many tickets at once and starves the other parts.
for wave in rest graph many; do printf '%s\n' "${files[@]}" | awk -v w="$wave" '(/^finish-graph-many$/ ? "many" : /^finish-graph/ ? "graph" : "rest") == w' | OUT=$out xargs -r -P "$(nproc)" -I{} bash -c 'timeout 200 bash "tests/$1.test.sh" >"$OUT/$1" 2>&1 || echo "exit $?" >"$OUT/$1.rc"' _ {}; done
failed=0; for n in "${files[@]}"; do [ -e "$out/$n.rc" ] || continue
  failed=$((failed+1)); echo "FAIL $n ($(cat "$out/$n.rc"))"; grep '^FAIL' "$out/$n" || tail -5 "$out/$n"; done
leaked=$(cd "$live" && find . ! -type d)
[ -z "$leaked" ] || { echo "FAIL a test wrote to the inherited state dir (source tests/env.sh in it):"; head <<<"$leaked"; }
for s in "${skip[@]}"; do echo "skipped $s"; done
echo "$((${#files[@]}-failed))/${#files[@]} test files passed"; [ $failed = 0 ] && [ -z "$leaked" ]
