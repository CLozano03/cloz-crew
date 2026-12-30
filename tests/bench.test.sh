#!/usr/bin/env bash
# The accept rule of bench/compare.py on made-up results, and the doors of the box.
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
# the box: shut as shipped; each door reopened is named. Needs what a trial needs (bwrap, pi, a login) and the internet.
if command -v bwrap >/dev/null && [ -x "$HOME/.cloz-pi/runtime/node_modules/.bin/pi" ] && curl -s -m 10 -o /dev/null https://api.anthropic.com/; then
  door() { BENCH_CONF=$PWD bash -c ". bench/run.sh; $1; doors" 2>&1; }
  shut=$(door :) || { echo "FAIL the box as shipped: $shut"; rc=1; }
  open() { out=$(door "$1") && { echo "FAIL not noticed: $1"; rc=1; }; grep -q "DOOR OPEN $2" <<<"$out" || { echo "FAIL $1: $out"; rc=1; }; }
  # the old mount of all of pi/ put back
  open 'eval "$(declare -f online | sed "s|--ro-bind .\$s/net.sock|--ro-bind \$conf/pi /tmp/conf-pi &|")"' files
  open 'ALLOW="$ALLOW github.com"' 'network: github.com'
  open 'eval "$(declare -f box | sed "s|--clearenv||")"' environment
  # the same old mount put back where a trial or a review builds its own list
  old='args+=\" --ro-bind \$conf/pi /tmp/conf-pi\"'
  for f in trial review; do open "eval \"\$(declare -f $f | sed \"s|NETLOG=|$old; NETLOG=|\")\"" files; done
  open "eval \"\$(declare -f prep | sed \"s|for s in .*cloz-worker-report|$old;\\n&|\")\"" files
  open 'eval "$(declare -f online | sed "s|\.anthropic\.refresh = \"\"|.|")"' login
else echo "skipped: the box (no bwrap, pi or internet)"; fi
exit $rc
