#!/usr/bin/env bash
# Tests for the small path: cloz-small (scripts/small.sh) and the one-ticket rule of ticket-check.sh. Run: tests/small.test.sh
set -uo pipefail
. "$(dirname "$0")/env.sh"
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home; mkdir -p "$CLOZ_HOME"; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cd "$T" && git init -q repo && cd repo
git config user.email t@t; git config user.name t
seq 10 > a.txt; git add a.txt; git commit -qm init
sm() { "$S/small.sh" "$@" 2>&1; }
rc() { "$@" >/dev/null 2>&1; echo $?; }
ck() { printf '%s' "$2" | "$S/small.sh" check "$PWD/$1" 2>&1; }
lines() { seq -f 'l%g' "$1"; }

ok "done with none open says so" 'o=$(sm done); [ $? = 1 ] && [[ $o == *"no small task open"* ]]'
ok "check with none open is 3" '[ "$(rc ck a.txt x)" = 3 ]'
ok "a worker cannot start" '[ "$(CLOZ_WORKER=1 rc "$S/small.sh" start x)" = 1 ] && [ ! -e .git/cloz-small ]'
lines 500 >> a.txt; lines 500 > wip.txt # changes before the start
before=$(cat a.txt wip.txt | cksum); status=$(git status --porcelain)
ok "start opens" 'sm start "fix the thing" >/dev/null && [ -e .git/cloz-small ]'
ok "a second start is refused" 'o=$(sm start other); [ $? = 1 ] && [[ $o == *"fix the thing"* ]]'
ok "earlier changes are not counted" '[ "$(rc ck b.py "$(lines 100)")" = 0 ]'
ok "earlier changes are not touched" '[ "$(cat a.txt wip.txt | cksum)" = "$before" ] && [ "$(git status --porcelain)" = "$status" ]'
ok "over 150 lines in one change is refused with alternatives" 'o=$(ck b.py "$(lines 151)"); [ $? = 1 ] && [[ $o == *150* && $o == *worker* && $o == *cloz-plan* ]]'
lines 100 > b.py
ok "lines since the start add up" '[ "$(rc ck c.py "$(lines 51)")" = 1 ] && [ "$(rc ck c.py "$(lines 49)")" = 0 ]'
ok "rewriting a file counts it once" '[ "$(rc ck b.py "$(lines 140)")" = 0 ]'
for p in scripts/guard.ts install.sh db/schema.sql src/queue.py .git/config; do
  ok "risky path refused: $p" 'o=$(ck "$p" x); [ $? = 1 ] && [[ $o == *cloz-plan* ]]'; done
mkdir -p d; ln -s ../install.sh d/x
ok "symlink to a risky path is refused" '[ "$(rc ck d/x y)" = 1 ]'
ok "a worker cannot use it" '[ "$(printf x | CLOZ_WORKER=1 rc "$S/small.sh" check "$PWD/b.py")" = 1 ]'
echo 'ig/' >> .git/info/exclude
ok "a gitignored file is refused: it would not add up" 'o=$(ck ig/a x); [ $? = 1 ] && [[ $o == *ignored* && $o == *cloz-plan* ]]'
out=$(sm done)
ok "done prints only what changed since the start" '[[ $out == *b.py* && $out != *a.txt* && $out != *wip.txt* ]] && [ ! -e .git/cloz-small ]'
ok "both ends leave an event" 'grep -q "\"type\":\"small.start\"" "$CLOZ_HOME/events.jsonl" && grep -q "\"type\":\"small.done\"" "$CLOZ_HOME/events.jsonl"'

# one-worker path: .scratch/small-<slug>/ with one ticket needs no spec.md and no .approved
I=.scratch/small-x/issues; mkdir -p "$I"
t() { printf '# t\n\n**Blocked by:** None\n%s\n- [ ] y\n' "${2:-}" > "$I/$1.md"; }
t 01-a
ok "one small ticket passes" '[ "$(rc "$S/ticket-check.sh" "$I")" = 0 ]'
printf '# t\n' > "$I/01-a.md"
ok "it still needs Blocked by and a checkbox" 'o=$("$S/ticket-check.sh" "$I" 2>&1); [[ $o == *"Blocked by"* && $o == *checkbox* && $o != *spec.md* ]]'
t 01-a; t 02-b
ok "a second ticket brings the normal rules to all" 'o=$("$S/ticket-check.sh" "$I/01-a.md" 2>&1); [ $? = 6 ] && [[ $o == *spec.md* && $o == *"not approved"* ]]'
rm "$I/02-b.md"; t 02-fix-a "Fix-of: $PWD/$I/01-a.md"
ok "a hand-written Fix-of does not count as a fix" '[ "$(rc "$S/ticket-check.sh" "$I/01-a.md")" = 6 ]'
D=$(. "$S/lib.sh" && echo "$CLOZ_DIR"); mkdir -p "$D/fixes"; echo "1-2 02-fix-a" > "$D/fixes/01-a-1"
ok "the generated fix ticket and its original pass" '[ "$(rc "$S/ticket-check.sh" "$I")" = 0 ]'
mkdir -p .scratch/big/issues; cp "$I/01-a.md" .scratch/big/issues/
ok "other features still need spec and approval" '[ "$(rc "$S/ticket-check.sh" .scratch/big/issues)" = 6 ]'
exit $fail
