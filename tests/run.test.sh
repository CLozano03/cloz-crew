#!/usr/bin/env bash
# tests/run.sh: which test files it picks, asked with --list (nothing is run), in a copy of this repo.
. "$(dirname "$0")/env.sh"
cd "$(dirname "$0")/.." || exit 1
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; fail=0
export HOME=$T GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset CLOZ_TEST_BASE
mkdir "$T/r"; git ls-files -co --exclude-standard | tar c -T - | tar x -C "$T/r"
cd "$T/r" && git init -qb develop && git add -A && git commit -qm base && git checkout -qb x || exit 1
graph=$(ls tests/finish-graph*.test.sh | wc -l)
# $1 = name, $2 = run | skip, $3 = the change, $4.. = run.sh arguments
check() {
  local name=$1 want=$2 o ran skipped
  eval "$3"; shift 3
  o=$(tests/run.sh --list "$@" 2>&1)
  ran=$(grep -c '^finish-graph' <<<"$o"); skipped=$(grep -c '^skipped finish-graph.*--all runs it' <<<"$o")
  if { [ $want = run ] && [ $ran = $graph ] && [ $skipped = 0 ]; } || { [ $want = skip ] && [ $ran = 0 ] && [ $skipped = $graph ]; }; then
    echo "ok   $name"; else echo "FAIL $name (ran $ran, skipped $skipped of $graph)"; fail=1; fi
  git reset -q --hard develop; git clean -qfd
}
check "a doc change skips them" skip 'echo x >> README.md'
check "an unrelated script skips them" skip 'echo x >> scripts/tutorial.sh'
check "finish.mts runs them" run 'echo >> scripts/lib/finish.mts'
check "wt.sh runs them" run 'echo >> scripts/wt.sh'
check "a file reached only through another runs them" run 'echo >> scripts/lib/session.mts'
check "a committed change runs them" run 'echo >> scripts/wt.sh; git commit -qam c'
check "an extension a graph test starts runs them" run 'echo >> pi/extensions/crew-inbox.ts'
check "the lock file runs them" run 'echo >> scripts/lib/graph/package-lock.json'
check "an untracked file under lib/graph runs them" run 'echo x > scripts/lib/graph/new.mts'
check "a profile runs them" run 'echo >> profiles/review.conf'
check "a deleted dependency runs them" run 'git rm -q scripts/lib/session.mts; git commit -qm d'
check "--all runs them" run 'echo x >> README.md' --all
check "no base commit runs them" run 'export CLOZ_TEST_BASE=nope'
unset CLOZ_TEST_BASE
check "an unreadable dependency runs them" run 'chmod 000 scripts/lib/session.mts'
chmod 644 scripts/lib/session.mts
check "an empty list runs them" run 'rm scripts/finish.sh tests/finish-graph.setup.sh; : > scripts/finish.sh; git commit -qam e; git branch -qf develop'
exit $fail
