#!/usr/bin/env bash
# Replays solved tickets to measure the flow. Each trial starts at the parent of the real commit, in a sandbox that hides the
# real repo, its later history and the cloz state; it is graded with the tests of the real commit, which the worker never sees.
#   bench/run.sh check            no model: the box doors are shut, and the tests fail before the real commit and pass after it
#   bench/run.sh <label> [runs]   run every task with the current profile and skills; results in $CLOZ_HOME/bench/<label>/results.tsv
#   bench/run.sh report <label>...
#   bench/run.sh compare <base> <other>   paired by ticket; the accept rule is in bench/compare.py
# Env: BENCH_CONF=<checkout> skills and profile to test (default this repo) · BENCH_MODEL · BENCH_JOBS=4 · BENCH_CONTEXT=0 (no AGENTS.md) · BENCH_TASKS=<regex on commit>
# The agent's box: of today's files only the extension (BOXPI), the trial's skills and ticket, and the agent settings and login;
# of the network only the hosts in ALLOW. Not shut: the login can call the model API with anything it offers (web search).
# Differences from a real worker: no MCP, no mailbox, print mode, no review or fix afterwards.
set -uo pipefail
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
  s=$(mktemp -d); mkdir "$s/agent"; jq 'del(.packages, .extensions)' "$A/settings.json" > "$s/agent/settings.json"
  cp "$A/models-store.json" "$s/agent/" 2>/dev/null
  for f in $BOXPI; do x+=(--ro-bind "$conf/pi/$f" "/tmp/conf-pi/$f"); done
  while [ "$1" != -- ]; do x+=("$1"); shift; done; shift
  # shellcheck disable=SC2086
  node "$here/net.mjs" serve "$s/net.sock" $ALLOW >> "${NETLOG:-/dev/null}" & p=$!
  until [ -S "$s/net.sock" ]; do kill -0 $p 2>/dev/null || return 1; sleep 0.1; done
  # the real auth.json, so a token refreshed in the box is not lost
  box "$d" --bind "$s/agent" "$A" --bind "$A/auth.json" "$A/auth.json" --ro-bind-try "$A/bin" "$A/bin" "${x[@]}" \
    --ro-bind "$s/net.sock" /tmp/net.sock --ro-bind "$here/net.mjs" /tmp/net.mjs \
    --setenv PI_CODING_AGENT_DIR "$A" --setenv CLOZ_WORKER 1 --setenv CLOZ_DIR /tmp/state -- node /tmp/net.mjs run /tmp/net.sock "$@"
  rc=$?; kill $p; rm -rf "$s"; return $rc; }
doors() { # from inside the agent's box: says which door is open
  local t rc; t=$(mktemp -d)
  online "$t" --setenv A "$A" --setenv repo "$repo" --setenv BOXPI "$BOXPI" -- bash -c 'rc=0
    ok=" $HOME/.gitconfig $A/auth.json $A/settings.json $A/models-store.json /tmp/net.sock /tmp/net.mjs "
    for f in $BOXPI; do ok+="/tmp/conf-pi/$f "; done
    seen=$(find "$HOME" /tmp /var/tmp /run /mnt \( -path "$repo" -o -path "$HOME/.cloz-pi/runtime" -o -path "$A/bin" \) -prune -o \( -type f -o -type s \) -print \
      | while read -r f; do case $ok in *" $f "*) ;; *) echo "$f";; esac; done)
    [ -z "$seen" ] || { echo "DOOR OPEN files: $(wc -l <<<"$seen") not in the list, e.g. $(head -3 <<<"$seen" | tr "\n" " ")"; rc=1; }
    env=$(env -0 | cut -z -d= -f1 | tr "\\0" "\\n" | grep -vxE "HOME|PATH|LANG|TERM|PWD|OLDPWD|SHLVL|_|PI_CODING_AGENT_DIR|CLOZ_WORKER|CLOZ_DIR|HTTPS?_PROXY|NO_PROXY|NODE_USE_ENV_PROXY|A|repo|BOXPI" | tr "\n" " ")
    [ -z "$env" ] || { echo "DOOR OPEN environment: $env"; rc=1; }
    node --experimental-strip-types -e "import(\"/tmp/conf-pi/extensions/truncate-bash.ts\")" >/dev/null 2>&1 || { echo "BOX BROKEN: the extension does not load (BOXPI misses an import?)"; rc=1; }
    curl -s -m 20 -o /dev/null https://api.anthropic.com/v1/models || { echo "BOX BROKEN: the model API does not answer"; rc=1; }
    for h in github.com api.github.com raw.githubusercontent.com; do
      if curl -s -m 20 -o /dev/null "https://$h" || curl -s -m 20 --noproxy "*" -o /dev/null "https://$h"; then echo "DOOR OPEN network: $h answers"; rc=1; fi; done
    exit $rc'; rc=$?; rm -rf "$t"; return $rc; }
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
report() { local l; for l in "$@"; do echo "== $l"; awk -F'\t' '
  {t[$1]=t[$1] " " $3; n++; ok+=$3=="pass"; er+=$3=="error"; c+=$5; s+=$4; if($6=="DONE"&&$3=="fail")lie++}
  END{for(k in t) print k ":" t[k]; printf "pass %d/%d · errors %d · DONE but tests fail %d · $%.2f/trial · %d s/trial\n", ok, n-er, er, lie, c/n, s/n}' "$out/$l/results.tsv"; done; }
compare() { python3 "$here/compare.py" "$out/$1/results.tsv" "$out/$2/results.tsv"; }
export -f setup box online grade check prep trial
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
