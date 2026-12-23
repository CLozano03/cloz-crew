#!/usr/bin/env bash
# Runs tests/*.test.sh in parallel; prints failures only. Exit 1 on any failure.
# spawn-ready (25 s of deliberate waits) runs only with --all or when worker launching changed since $CLOZ_TEST_BASE (default develop).
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
out=$(mktemp -d); trap 'rm -rf "$out"' EXIT
skip=()
[ -x dashboard/.venv/bin/python ] || skip+=("dashboard (no dashboard/.venv)")
if [ "${1:-}" != --all ]; then
  # no base to compare with: run it
  if base=$(git merge-base HEAD "${CLOZ_TEST_BASE:-develop}" 2>/dev/null); then
    changed=$(git diff --name-only "$base"; git ls-files --others --exclude-standard)
    launch=$(printf '%s\n' scripts/spawn.sh scripts/lib.sh scripts/lib/agent-state.sh scripts/lib/names.sh tests/spawn-ready.test.sh; grep -oE 'scripts/[a-z-]+\.sh' scripts/spawn.sh)
    grep -qxFf <(echo "$launch") <<<"$changed" || skip+=("spawn-ready (worker launching unchanged; --all runs it)")
  fi
fi
files=(); for f in tests/*.test.sh; do
  n=$(basename "$f" .test.sh); [[ " ${skip[*]/%/ } " == *" $n ("* ]] || files+=("$n"); done
printf '%s\n' "${files[@]}" | OUT=$out xargs -P "$(nproc)" -I{} bash -c 'timeout 200 bash "tests/$1.test.sh" >"$OUT/$1" 2>&1 || echo "exit $?" >"$OUT/$1.rc"' _ {}
failed=0; for n in "${files[@]}"; do [ -e "$out/$n.rc" ] || continue
  failed=$((failed+1)); echo "FAIL $n ($(cat "$out/$n.rc"))"; grep '^FAIL' "$out/$n" || tail -5 "$out/$n"; done
for s in "${skip[@]}"; do echo "skipped $s"; done
echo "$((${#files[@]}-failed))/${#files[@]} test files passed"; [ $failed = 0 ]
