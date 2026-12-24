#!/usr/bin/env bash
# Replays solved tickets to measure the flow. Each trial starts at the parent of the real commit, in a sandbox that hides the
# real repo, its later history and the cloz state; it is graded with the tests of the real commit, which the worker never sees.
#   bench/run.sh check            no model: the tests must fail before the real commit and pass after it
#   bench/run.sh <label> [runs]   run every task with the current profile and skills; results in $CLOZ_HOME/bench/<label>/results.tsv
#   bench/run.sh report <label>...
#   bench/run.sh compare <base> <other>   paired by ticket; the accept rule is in bench/compare.py
# Env: BENCH_CONF=<checkout> skills and profile to test (default this repo) · BENCH_MODEL · BENCH_JOBS=4 · BENCH_CONTEXT=0 (no AGENTS.md) · BENCH_TASKS=<regex on commit>
# Differences from a real worker: no MCP, no mailbox, print mode, no review or fix afterwards.
set -uo pipefail
repo=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd); repo=$(dirname "$(git -C "$repo" rev-parse --path-format=absolute --git-common-dir)")
export repo here=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")") conf=$(readlink -f "${BENCH_CONF:-$repo}") A=${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}
export out=${CLOZ_HOME:-$HOME/.local/state/cloz}/bench
tasks() { grep -v '^#' "$here/tasks.tsv" | grep -E "^(${BENCH_TASKS:-.*})"; }

setup() { # dir commit: a repo with only the ancestors of that commit
  git init -q -b develop "$1" && git -C "$1" fetch -q --upload-pack='git -c uploadpack.allowAnySHA1InWant=true upload-pack' "$repo" "$(git -C "$repo" rev-parse "$2")" \
    && git -C "$1" reset -q --hard FETCH_HEAD && git -C "$1" checkout -q -b work || return 1
  rm -f "$1/.git/FETCH_HEAD"; printf 'node_modules\n.scratch/\n' >> "$1/.git/info/exclude"
  ln -sfn "$HOME/.cloz-pi/runtime/node_modules" "$1/pi/node_modules"; }
box() { # dir extra-bwrap-args... -- cmd...: home is empty except what is listed; the trial sits at the real repo's path
  local d=$1 x=() v; shift
  for v in $(compgen -e | grep -E '^(CLOZ_|HERDR_|BENCH_|PI_)'); do x+=(--unsetenv "$v"); done
  while [ "$1" != -- ]; do x+=("$1"); shift; done; shift
  bwrap --ro-bind / / --dev /dev --proc /proc --tmpfs /tmp --tmpfs /mnt --tmpfs /run/user --tmpfs "$HOME" --ro-bind "$HOME/.cloz-pi" "$HOME/.cloz-pi" \
    --ro-bind-try "$HOME/.gitconfig" "$HOME/.gitconfig" --bind "$d" "$repo" --unshare-pid --die-with-parent --chdir "$repo" "${x[@]}" "$@"; }
grade() { # dir commit log: overlay the real tests, run them; 0 = all pass
  local d=$1 c=$2 log=$3 t rc=0 ts; ts=$(git -C "$repo" show --name-only --format= "$c" -- tests pi/tests)
  # shellcheck disable=SC2086
  git -C "$repo" archive "$c" -- $ts | tar -x -C "$d" || return 2
  for t in $ts; do case $t in
    tests/*.test.sh) box "$d" -- timeout 200 bash "$t";;
    pi/tests/*.test.ts) box "$d" -- timeout 200 node --experimental-strip-types --test "$t";;
    *) continue;; esac >> "$log" 2>&1 || { rc=1; echo "BENCH-FAIL $t" >> "$log"; }; done
  return $rc; }
check() { # commit
  local t a b; t=$(mktemp -d); setup "$t/b" "$1" && setup "$t/a" "$1~1" || { echo "$1 SETUP FAILED"; return 1; }
  local m; m=$(box "$t/b" -- bash -c 'for m in $(findmnt -rno TARGET); do [ "$m" != / ] && [ -d "$m$repo/.git" ] && echo "$m"; done; :')
  [ -z "$m" ] || { echo "$1 LEAK: the real repo is visible under $m"; rm -rf "$t"; return 1; }
  grade "$t/b" "$1" "$t/b.log"; b=$?; grade "$t/a" "$1" "$t/a.log"; a=$?
  if [ $b = 0 ] && [ $a = 1 ]; then echo "$1 ok"; else echo "$1 BAD after=$b before=$a: $(grep -h BENCH-FAIL "$t/b.log")"; fi; rm -rf "$t"; }
prep() { # skills...: puts the ticket in the trial; uses the caller's t f tk, fills its args (mounts) and sk (skill flags)
  local s d
  mkdir -p "$t/w/.scratch/$f/issues"; cp "$repo/.scratch/$f/spec.md" "$t/w/.scratch/$f/"; sed '/^## Second round/,$d; /^- \[.\] .*4612959/d' "$repo/.scratch/$tk" > "$t/w/.scratch/$tk" # added after the graded commit; a criterion on a commit the trial cannot have
  [ ! -f "$here/extra/$c.md" ] || cat "$here/extra/$c.md" >> "$t/w/.scratch/$tk" # what the hidden test demands and the ticket never said
  for s in "$@" cloz-worker-report; do
    for d in "$conf/skills" "$HOME/.agents/skills" "$A/npm/node_modules/@dietrichgebert/ponytail/skills"; do [ -f "$d/$s/SKILL.md" ] && break; done
    args+=" --ro-bind $(readlink -f "$d/$s") /tmp/skills/$s"; sk+=(--skill "/tmp/skills/$s"); done
  # the ticket a fix is for, and the review reports it points to, are part of its brief
  d=$(sed -n 's/^Fix-of: *//p' "$t/w/.scratch/$tk"); [ -z "$d" ] || sed '/^- \[.\] .*4612959/d' "$d" > "$t/w/.scratch/$f/issues/${d##*/}"
  for d in $(grep -oE "$HOME/\.local/state/cloz/[^ )]*/inbox/[^ )]*\.md" "$t/w/.scratch/$tk" | sort -u); do [ -f "$d" ] && args+=" --ro-bind $d $d"; done; }
trial() { # label run commit ticket
  local label=$1 n=$2 c=$3 tk=$4 o=$out/$1/$3.$2 t s0 rc g f=${4%%/*} prof m args= sk=()
  # resumable: a trial already scored is kept; errors are run again
  awk -F'\t' -v c="$c" -v n="$n" '$1==c && $2==n && $3!="error"{f=1} END{exit !f}' "$out/$label/results.tsv" 2>/dev/null && return
  t=$(mktemp -d); mkdir -p "$o" "$t/rep"; setup "$t/w" "$c~1" || { echo "$c.$n setup failed" >&2; return; }
  prof=$(. "$conf/profiles/implement.conf"; echo "$MODEL|$SKILLS"); m=${BENCH_MODEL:-${prof%|*}}
  prep ${prof#*|}
  s0=$(date +%s); local nc=; [ "${BENCH_CONTEXT:-1}" = 0 ] && nc=1
  # shellcheck disable=SC2086
  box "$t/w" $args --bind "$A" "$A" --tmpfs "$A/sessions" --tmpfs "$A/history" --ro-bind "$conf/pi" /tmp/conf-pi --bind "$t/rep" /tmp/rep \
    --setenv PI_CODING_AGENT_DIR "$A" --setenv CLOZ_WORKER 1 --setenv CLOZ_DIR /tmp/state -- \
    timeout -k 10 "${BENCH_TIMEOUT:-1200}" "$HOME/.cloz-pi/runtime/node_modules/.bin/pi" -p --mode json --no-session --model "anthropic/$m" \
    --tools read,grep,find,ls,edit,write,bash -ne -e /tmp/conf-pi/extensions/truncate-bash.ts -ns "${sk[@]}" ${nc:+-nc} \
    "/skill:cloz-implement Also apply these skills: ${prof#*|}. Read $repo/.scratch/$tk. When done, write /tmp/rep/report.md per /skill:cloz-worker-report. Be terse." \
    < /dev/null 2> "$o/err" | grep '"type":"message_end"' > "$o/session.jsonl"; rc=${PIPESTATUS[0]}
  local secs=$(( $(date +%s) - s0 )); cp "$t/rep/report.md" "$o/" 2>/dev/null
  git -C "$t/w" add -A; git -C "$t/w" diff --cached develop > "$o/diff.patch"
  : > "$o/grade.log"; grade "$t/w" "$c" "$o/grade.log"; g=$?
  # an API or launch error is not a failed ticket: kept apart as "error"
  local r=fail; [ $g = 0 ] && r=pass; case $rc in 124|137) r=timeout;; esac
  jq -se 'map(select(.message.role=="assistant"))|length>0 and (last.message.stopReason!="error")' "$o/session.jsonl" >/dev/null || r=error
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$c" "$n" "$r" "$secs" "$(jq -s '[.[].message.usage.cost.total//0]|add//0' "$o/session.jsonl")" \
    "$(grep -m1 -oE 'STATUS: *[A-Z]+' "$o/report.md" 2>/dev/null | grep -oE '[A-Z]+$' || echo none)" "$m" | tee -a "$out/$label/results.tsv"; rm -rf "$t"; }
report() { local l; for l in "$@"; do echo "== $l"; awk -F'\t' '
  {t[$1]=t[$1] " " $3; n++; ok+=$3=="pass"; er+=$3=="error"; c+=$5; s+=$4; if($6=="DONE"&&$3=="fail")lie++}
  END{for(k in t) print k ":" t[k]; printf "pass %d/%d · errors %d · DONE but tests fail %d · $%.2f/trial · %d s/trial\n", ok, n-er, er, lie, c/n, s/n}' "$out/$l/results.tsv"; done; }
compare() { python3 "$here/compare.py" "$out/$1/results.tsv" "$out/$2/results.tsv"; }
export -f setup box grade check prep trial
[ "${BASH_SOURCE[0]}" = "$0" ] || return 0 # sourced by review.sh
case ${1:-} in
  check) tasks | cut -f1 | xargs -P 8 -I{} bash -c 'check {}' | sort | awk '{print} !/ ok$/{bad=1} END{exit bad}';;
  report) shift; report "$@";;
  compare) compare "$2" "$3";;
  ''|-*) sed -n '2,10s/^# //p' "$0"; exit 2;;
  *) label=$1; mkdir -p "$out/$label"; total=$(( $(tasks | wc -l) * ${2:-1} )); echo "$total trials, results in $out/$label"
     for n in $(seq "${2:-1}"); do tasks | sed "s/^/$label\t$n\t/"; done | tr '\t' '\n' | xargs -P "${BENCH_JOBS:-4}" -n4 bash -c 'trial "$@"' _
     report "$label";;
esac
