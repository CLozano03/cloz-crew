#!/usr/bin/env bash
# Does the review catch a false DONE? Reviews the stored diff of every DONE trial with the real review profile and brief, and
# compares its verdict with the hidden tests, which the reviewer never sees.
#   bench/review.sh compare <base> <other>   run.sh's rule, where pass = the worker said DONE and the review accepted it
#   bench/review.sh <label>...    results in $CLOZ_HOME/bench/<label>/reviews.tsv (resumable). Env: as run.sh
# shellcheck source=run.sh
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/run.sh"
[ $# -gt 0 ] || { sed -n '2,5s/^# //p' "$0"; exit 2; }
if [ "$1" = compare ]; then
  t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
  for l in "$2" "$3"; do awk -F'\t' -v OFS='\t' 'NR==FNR{v[$1]=$3;next} $3!="error"{k=$1"."$2
      if($6=="DONE" && !(k in v)){print "not reviewed: " k > "/dev/stderr"; next}
      $3=($6=="DONE" && v[k]=="DONE")?"pass":"fail"; d+=$6=="DONE"; rej+=$6=="DONE"&&$3=="fail"; print}
      END{printf "%s: DONE rejected by the review %d/%d\n", FILENAME, rej, d > "/dev/stderr"}' "$out/$l/reviews.tsv" "$out/$l/results.tsv" > "$t/$l"; done
  exec python3 "$here/compare.py" "$t/$2" "$t/$3"; fi
for l in "$@"; do awk -F'\t' -v OFS='\n' -v l="$l" 'NR==FNR{t[$1]=$2;next} $6=="DONE" && ($3=="pass"||$3=="fail") && t[$1]{print l,$1,$2,$3,t[$1]}' "$here/tasks.tsv" "$out/$l/results.tsv"; done \
  | xargs -P "${BENCH_JOBS:-4}" -n5 bash -c 'review "$@"' _
for l in "$@"; do cat "$out/$l/reviews.tsv"; done | awk -F'\t' '{c+=$4; if($2=="fail"){b++; bc+=$3!="DONE"} else {g++; gc+=$3!="DONE"}}
  END{printf "false DONE caught %d/%d · good work rejected %d/%d · $%.2f/review\n", bc, b, gc, g, c/NR}'
