#!/usr/bin/env bash
# Does the review catch a false DONE? Reviews the stored diff of every DONE trial with the real review profile and brief, and
# compares its verdict with the hidden tests, which the reviewer never sees.
#   bench/review.sh compare <base> <other>   run.sh's rule, where pass = the worker said DONE and the review accepted it
#   bench/review.sh <label>...    results in $CLOZ_HOME/bench/<label>/reviews.tsv (resumable). Env: as run.sh
# shellcheck source=run.sh
. "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/run.sh"
review() { # label commit run result ticket
  local label=$1 c=$2 n=$3 res=$4 tk=$5 f=${5%%/*} o t prof m args= sk=() v sha cost
  o=$out/$label/$c.$n; awk -F'\t' -v k="$c.$n" '$1==k{f=1} END{exit !f}' "$out/$label/reviews.tsv" 2>/dev/null && return
  t=$(mktemp -d); mkdir -p "$t/rep"; setup "$t/w" "$c~1" && prep code-review || { echo "$c.$n setup failed" >&2; return; }
  git -C "$t/w" apply --index "$o/diff.patch" && git -C "$t/w" -c user.name=w -c user.email=w@w commit -qm work --no-verify || { echo "$c.$n: diff does not apply" >&2; return; }
  sha=$(git -C "$t/w" rev-parse HEAD); prof=$(. "$conf/profiles/review.conf"; echo "$MODEL"); m=${BENCH_MODEL:-$prof}
  cp "$o/report.md" "$t/rep/worker.md"
  printf '%s\n' "Review the work of task ${tk##*/}. Do not fix anything; report findings." "Ticket (spec is its sibling spec.md): $repo/.scratch/$tk" \
    "Worker report: /tmp/rep/worker.md" "Branch: work" "Worktree: $repo" "Commit: $sha" \
    "Review that exact commit (git -C $repo diff develop $sha) against the ticket. STATUS: DONE if OK, FAIL with findings otherwise." > "$t/rep/brief.md"
  # shellcheck disable=SC2086
  box "$t/w" $args --bind "$A" "$A" --tmpfs "$A/sessions" --tmpfs "$A/history" --ro-bind "$conf/pi" /tmp/conf-pi --bind "$t/rep" /tmp/rep \
    --setenv PI_CODING_AGENT_DIR "$A" --setenv CLOZ_WORKER 1 --setenv CLOZ_DIR /tmp/state -- \
    timeout -k 10 900 "$HOME/.cloz-pi/runtime/node_modules/.bin/pi" -p --mode json --no-session --model "anthropic/$m" \
    --tools read,grep,find,ls,write,bash -ne -e /tmp/conf-pi/extensions/truncate-bash.ts -ns "${sk[@]}" \
    "/skill:code-review Read /tmp/rep/brief.md. When done, write /tmp/rep/report.md per /skill:cloz-worker-report. Be terse." \
    < /dev/null 2> "$o/review.err" | grep '"type":"message_end"' > "$o/review.jsonl"
  cp "$t/rep/report.md" "$o/review.md" 2>/dev/null; rm -rf "$t"
  v=$(grep -m1 -oE 'STATUS: *[A-Z]+' "$o/review.md" 2>/dev/null | grep -oE '[A-Z]+$') || { echo "$c.$n: no verdict" >&2; return; }
  cost=$(jq -s '[.[].message.usage.cost.total//0]|add//0' "$o/review.jsonl")
  printf '%s\t%s\t%s\t%s\n' "$c.$n" "$res" "$v" "$cost" | tee -a "$out/$label/reviews.tsv"; }
export -f review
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
