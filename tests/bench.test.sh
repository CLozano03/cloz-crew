#!/usr/bin/env bash
# The accept rule of bench/compare.py on made-up results.
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
tsv() { for c in $(seq 10); do for n in 1 2 3; do printf 'c%s\t%s\t%s\t1\t%s\tDONE\tm\n' "$c" "$n" "$1" "$2"; done; done; }
tsv fail 1 > "$t/bad"; tsv pass 1 > "$t/good"; tsv pass 0.5 > "$t/cheap"
rc=0; want() { out=$(python3 bench/compare.py "$t/$1" "$t/$2" | tail -1); [ "$out" = "verdict: $3" ] || { echo "FAIL $1 vs $2: $out"; rc=1; }; }
want bad good BETTER
want good good "not proven"
want good cheap CHEAPER
want good bad "not proven"
exit $rc
