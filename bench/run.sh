#!/usr/bin/env bash
# Replays solved tickets to measure the flow. Each trial starts at the parent of the real commit, in a sandbox that hides the
# real repo, its later history and the cloz state; it is graded with the tests of the real commit, which the worker never sees.
#   bench/run.sh check            no model: the box doors are shut, and the tests fail before the real commit and pass after it
#   bench/run.sh <label> [runs]   run every task with the current profile and skills; results in $CLOZ_HOME/bench/<label>/results.tsv
#   bench/run.sh report <label>...
#   bench/run.sh compare <base> <other>   paired by ticket; the accept rule is in bench/compare.py
# Env: BENCH_CONF=<checkout> skills and profile to test (default this repo) · BENCH_MODEL · BENCH_JOBS=4 · BENCH_CONTEXT=0 (no AGENTS.md) · BENCH_TASKS=<regex on commit>
# The agent's box: of today's files only the extension (BOXPI), the trial's skills and ticket, and the agent settings and access token;
# of the network only the hosts in ALLOW. Not shut: the login can call the model API with anything it offers (web search).
# Differences from a real worker: no MCP, no mailbox, print mode, no review or fix afterwards.
set -uo pipefail
unset BENCH_PROBE # set only by doors: a real trial must run pi
repo=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd); repo=$(dirname "$(git -C "$repo" rev-parse --path-format=absolute --git-common-dir)")
export repo here=$(dirname "$(readlink -f "${BASH_SOURCE[0]}")") conf=$(readlink -f "${BENCH_CONF:-$repo}") A=${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}
export out=${CLOZ_HOME:-$HOME/.local/state/cloz}/bench
export ALLOW="api.anthropic.com platform.claude.com console.anthropic.com registry.npmjs.org" # registry: npm ci hangs without it
export BOXPI="extensions/truncate-bash.ts lib/prefs.ts lib/json-file.ts lib/truncate-output.ts" # the one extension and its imports
tasks() { grep -v '^#' "$here/tasks.tsv" | grep -E "^(${BENCH_TASKS:-.*})"; }

setup() { # dir commit: a repo with only the ancestors of that commit
  git init -q -b develop "$1" && git -C "$1" fetch -q --upload-pack='git -c uploadpack.allowAnySHA1InWant=true upload-pack' "$repo" "$(git -C "$repo" rev-parse "$2")" \
    && git -C "$1" reset -q --hard FETCH_HEAD && git -C "$1" checkout -q -b work || return 1
  rm -f "$1/.git/FETCH_HEAD"; printf 'node_modules\n.scratch/\n' >> "$1/.git/info/exclude"
  ln -sfn "$HOME/.cloz-pi/runtime/node_modules" "$1/pi/node_modules"; }
box() { # dir extra-bwrap-args... -- cmd...: no network, home is empty except what is listed; the trial sits at the real repo's path
  local d=$1 x=(); shift
  while [ "$1" != -- ]; do x+=("$1"); shift; done; shift
  # /run and /var/tmp too: the docker socket and WSL interop would be ways out
  # the environment holds secrets and, as exported functions, this script
  bwrap --clearenv --setenv HOME "$HOME" --setenv PATH "$PATH" --setenv LANG "${LANG:-C.UTF-8}" --setenv TERM "${TERM:-dumb}" --ro-bind / / --dev /dev --proc /proc --tmpfs /tmp --tmpfs /var/tmp --tmpfs /mnt --tmpfs /run --tmpfs "$HOME" \
    --ro-bind "$HOME/.cloz-pi/runtime" "$HOME/.cloz-pi/runtime" --ro-bind-try "$HOME/.gitconfig" "$HOME/.gitconfig" \
    --bind "$d" "$repo" --unshare-net --unshare-pid --die-with-parent --chdir "$repo" "${x[@]}" "$@"; }
online() { # like box, for the agent: adds the extension, a new agent dir and the proxy to ALLOW
  local d=$1 x=() f s p rc; shift
  # no refresh token in the box: its auth.json.lock would be its own, so the boxes and the host could refresh it at once.
  # The host refreshes first, under the lock it shares, so the access token outlasts the trial.
  if jq -e '.anthropic.type=="oauth"' "$A/auth.json" >/dev/null; then
    PI_CODING_AGENT_DIR=$A "$HOME/.cloz-pi/runtime/node_modules/.bin/pi" auth print-bearer-token --provider anthropic \
      --min-expiry "$(( (${BENCH_TIMEOUT:-1200} + 600) / 60 ))m" >/dev/null || return 1; fi
  s=$(mktemp -d); mkdir "$s/agent"; jq 'del(.packages, .extensions)' "$A/settings.json" > "$s/agent/settings.json"
  jq 'with_entries(select(.key=="anthropic")) | if .anthropic.type=="oauth" then .anthropic.refresh = "" else . end' "$A/auth.json" > "$s/agent/auth.json"
  cp "$A/models-store.json" "$s/agent/" 2>/dev/null
  for f in $BOXPI; do x+=(--ro-bind "$conf/pi/$f" "/tmp/conf-pi/$f"); done
  while [ "$1" != -- ]; do x+=("$1"); shift; done; shift
  # doors: the same box as this trial or review, with the probe where pi would run
  [ -z "${BENCH_PROBE:-}" ] || { x+=(--ro-bind "$here/probe.sh" /tmp/probe.sh); set -- bash /tmp/probe.sh "$A" "$repo" "$BOXPI" "$BENCH_PROBE"; }
  # shellcheck disable=SC2086
  node "$here/net.mjs" serve "$s/net.sock" $ALLOW >> "${NETLOG:-/dev/null}" & p=$!
  until [ -S "$s/net.sock" ]; do kill -0 $p 2>/dev/null || return 1; sleep 0.1; done
  box "$d" --bind "$s/agent" "$A" --ro-bind-try "$A/bin" "$A/bin" "${x[@]}" \
    --ro-bind "$s/net.sock" /tmp/net.sock --ro-bind "$here/net.mjs" /tmp/net.mjs \
    --setenv PI_CODING_AGENT_DIR "$A" --setenv CLOZ_WORKER 1 --setenv CLOZ_DIR /tmp/state -- node /tmp/net.mjs run /tmp/net.sock "$@"
  rc=$?; kill $p; rm -rf "$s"; return $rc; }
doors() { # runs a real trial and a real review with the probe in place of pi: says which door is open
  local t; t=$(mktemp -d)
  ( out=$t; grade() { :; }
    IFS=$'\t' read -r c tk _ < <(tasks); o=$out/doors/$c.1; mkdir -p "$out/doors"
    skills=$(. "$conf/profiles/implement.conf"; echo "$SKILLS")
    BENCH_PROBE="$skills cloz-worker-report" trial doors 1 "$c" "$tk" >/dev/null
    printf 'diff --git a/probe b/probe\nnew file mode 100644\n--- /dev/null\n+++ b/probe\n@@ -0,0 +1 @@\n+x\n' > "$o/diff.patch"; : > "$o/report.md"
    BENCH_PROBE="code-review cloz-worker-report" review doors "$c" 1 pass "$tk" >/dev/null 2>&1 )
  local rc=0 f
  for f in err review.err; do
    grep -hE '^(DOOR OPEN|BOX BROKEN)' "$t"/doors/*/$f 2>/dev/null && rc=1
    grep -qx 'probe ran' "$t"/doors/*/$f 2>/dev/null || { echo "BOX BROKEN: the probe did not run ($f): $(tail -3 "$t"/doors/*/$f 2>&1)"; rc=1; }
  done
  rm -rf "$t"; return $rc; }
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
  local m; m=$(box "$t/b" -- bash -c 'for m in $(findmnt -rno TARGET); do [ "$m" != / ] && [ -d "$m$0/.git" ] && echo "$m"; done; :' "$repo")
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
  NETLOG=$o/proxy.log online "$t/w" $args --bind "$t/rep" /tmp/rep -- \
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
  NETLOG=$o/review-proxy.log online "$t/w" $args --bind "$t/rep" /tmp/rep -- \
    timeout -k 10 900 "$HOME/.cloz-pi/runtime/node_modules/.bin/pi" -p --mode json --no-session --model "anthropic/$m" \
    --tools read,grep,find,ls,write,bash -ne -e /tmp/conf-pi/extensions/truncate-bash.ts -ns "${sk[@]}" \
    "/skill:code-review Read /tmp/rep/brief.md. When done, write /tmp/rep/report.md per /skill:cloz-worker-report. Be terse." \
    < /dev/null 2> "$o/review.err" | grep '"type":"message_end"' > "$o/review.jsonl"
  cp "$t/rep/report.md" "$o/review.md" 2>/dev/null; rm -rf "$t"
  v=$(grep -m1 -oE 'STATUS: *[A-Z]+' "$o/review.md" 2>/dev/null | grep -oE '[A-Z]+$') || { echo "$c.$n: no verdict" >&2; return; }
  cost=$(jq -s '[.[].message.usage.cost.total//0]|add//0' "$o/review.jsonl")
  printf '%s\t%s\t%s\t%s\n' "$c.$n" "$res" "$v" "$cost" | tee -a "$out/$label/reviews.tsv"; }
report() { local l; for l in "$@"; do echo "== $l"; awk -F'\t' '
  {t[$1]=t[$1] " " $3; n++; ok+=$3=="pass"; er+=$3=="error"; c+=$5; s+=$4; if($6=="DONE"&&$3=="fail")lie++}
  END{for(k in t) print k ":" t[k]; printf "pass %d/%d · errors %d · DONE but tests fail %d · $%.2f/trial · %d s/trial\n", ok, n-er, er, lie, c/n, s/n}' "$out/$l/results.tsv"; done; }
compare() { python3 "$here/compare.py" "$out/$1/results.tsv" "$out/$2/results.tsv"; }
export -f setup box online grade check prep trial review
[ "${BASH_SOURCE[0]}" = "$0" ] || return 0 # sourced by review.sh
case ${1:-} in
  check) doors || exit 1; echo "doors ok: today's files and the network are shut"
    tasks | cut -f1 | xargs -P 8 -I{} bash -c 'check {}' | sort | awk '{print} !/ ok$/{bad=1} END{exit bad}';;
  report) shift; report "$@";;
  compare) compare "$2" "$3";;
  ''|-*) sed -n '2,12s/^# //p' "$0"; exit 2;;
  *) label=$1; mkdir -p "$out/$label"; total=$(( $(tasks | wc -l) * ${2:-1} )); echo "$total trials, results in $out/$label"
     for n in $(seq "${2:-1}"); do tasks | sed "s/^/$label\t$n\t/"; done | tr '\t' '\n' | xargs -P "${BENCH_JOBS:-4}" -n4 bash -c 'trial "$@"' _
     report "$label";;
esac
