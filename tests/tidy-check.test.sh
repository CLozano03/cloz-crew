#!/usr/bin/env bash
# tidy-check.sh: counts from git, fixed rule. Run: bash tests/tidy-check.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; fail=0
ck() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 ($2 != $3)"; fail=1; fi; }
export CLOZ_HOME=$T/home; unset CLOZ_ORCH_DIR
g() { git -c user.email=a@b -c user.name=a "$@"; }
cd "$T" && git init -q -b main r && cd r && g commit -q --allow-empty -m i
git branch old1; git branch old2; touch 1 2 3 4 5 6 7 8 9
o=$("$S/tidy-check.sh" 2>&1); ck "below both limits: ok, counts from git, no payload" "$o" "tidy-check: ok (9 dirty, 2 merged, 0 gone, 0d)"
touch 10; o=$("$S/tidy-check.sh" 2>&1); case "$o" in *"SUGGESTED"*"10 dirty"*"NOTIFY HUMAN: Lanzamos tidy"*) r=ok;; *) r="$o";; esac; ck "10 uncommitted files suggest, with the ask payload" "$r" ok
rm 10; git branch old3; o=$("$S/tidy-check.sh" 2>&1); case "$o" in *"SUGGESTED"*"3 merged"*"NOTIFY HUMAN"*) r=ok;; *) r="$o";; esac; ck "3 merged branches suggest" "$r" ok
# gone = an upstream is configured but its remote-tracking ref does not exist
gone() { git config "branch.$1.remote" origin; git config "branch.$1.merge" "refs/heads/$1"; }
cd "$T" && git init -q -b main g && cd g && g commit -q --allow-empty -m i && git remote add origin /nonexistent
git branch a; git branch b; gone a; gone b
o=$("$S/tidy-check.sh" 2>&1); ck "a branch both merged and gone counts once" "$o" "tidy-check: ok (0 dirty, 2 merged, 2 gone, 0d)"
git checkout -q -b c; g commit -q --allow-empty -m c; git checkout -q main; gone c
o=$("$S/tidy-check.sh" 2>&1); case "$o" in *"SUGGESTED"*"2 merged, 3 gone"*) r=ok;; *) r="$o";; esac; ck "an unmerged gone branch counts toward the 3" "$r" ok
o=$(cd "$T" && "$S/tidy-check.sh"); ck "not a repo is harmless" "$o" "tidy-check: not a git repo"
exit $fail
