#!/usr/bin/env bash
# session.sh: own copy for a second clozpi session. Temp repo, no models, no sessions. Run: tests/session.test.sh
. "$(dirname "$0")/env.sh"
R=$(cd "$(dirname "$0")/.." && pwd); S=$R/scripts; T=$(mktemp -d); trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
s() { "$S/session.sh" "$@"; }
alive() { sleep 100 >/dev/null 2>&1 & pid=$!; } # stands for a running clozpi
dead() { kill "$1"; wait "$1" 2>/dev/null; }
state() { bash -c '. "$1/lib.sh"; echo "$CLOZ_DIR"' _ "$S"; }
cd "$T" && git init -q -b develop repo && cd repo && printf 'node_modules/\n' > .gitignore && echo base > a.txt && echo base > b.txt && git add . && git commit -qm init
mkdir -p node_modules/dep .scratch/f; echo x > .scratch/f/spec.md; echo /.scratch >> .git/info/exclude
M=$PWD; D=$(state)

alive; one=$pid; alive; two=$pid
ok "first session stays in main" '[ -z "$(s open $one)" ]'
ok "nothing pending: list says nothing" '[ -z "$(s list)" ]'
echo dirty >> b.txt; s commit
ok "commit in main does nothing" '[ -n "$(git status --porcelain b.txt)" ]'; git checkout -q b.txt
C=$(s open $two)
ok "second session gets its own copy, named as the repo" '[ -d "$C" ] && [ "$C" != "$M" ] && [ "$(basename "$C")" = repo ] && [ "$(git -C "$C" branch --show-current)" = session/1 ]'
ok "copy has .scratch and dependencies" '[ -f "$C/.scratch/f/spec.md" ] && [ -d "$C/node_modules/dep" ] && [ -z "$(git -C "$C" status --porcelain)" ]'
ok "copy shares the cloz state (shell and ts)" '[ "$(cd "$C" && state)" = "$D" ] && [ "$(cd "$C" && node --input-type=module -e "import {stateDir} from \"$S/lib/shared.mts\"; console.log(stateDir().dir)")" = "$D" ]'

echo mine > "$C/a.txt"; (cd "$C" && s commit)
ok "commit in the copy" '[ -z "$(git -C "$C" status --porcelain)" ] && [ "$(git -C "$C" show HEAD:a.txt)" = mine ] && ! git -C "$C" show --name-only --format= HEAD | grep -qE "node_modules|scratch"'
echo loose >> b.txt
ok "list: uncommitted in any worktree and copies not pushed up" 'o=$(s list); echo "$o" | grep -q "uncommitted: $M (develop): 1" && echo "$o" | grep -q "copy 1: 1 commit"'
ok "up: clean, leaves main uncommitted work alone" '(cd "$C" && s up) >/dev/null && [ "$(cat a.txt)" = mine ] && grep -q loose b.txt && [ "$(git status --porcelain)" = " M b.txt" ] && [ -z "$(git stash list)" ] && ! s list | grep -q "copy 1"'

echo theirs > "$C/b.txt"; (cd "$C" && s commit); before=$(git rev-parse develop)
ok "up refuses a file uncommitted in main and says which" '! o=$(s up 1 2>&1) && echo "$o" | grep -q b.txt && [ "$(git rev-parse develop)" = $before ] && grep -q loose b.txt'
git checkout -q b.txt; echo main > b.txt; git commit -qam main-b; before=$(git rev-parse develop)
ok "up refuses a conflict and says which" '! o=$(s up 1 2>&1) && echo "$o" | grep -q "conflict.*b.txt" && [ "$(git rev-parse develop)" = $before ] && [ -z "$(git status --porcelain)" ]'
ok "drop refuses a live or pending copy" '! s drop 1 2>/dev/null && [ -d "$C" ]'

git checkout -q -b other; git -C "$C" reset -q --hard develop; echo new > "$C/c.txt"; (cd "$C" && s commit)
ok "up with develop not checked out moves only the branch" 's up 1 >/dev/null && [ "$(git show develop:c.txt)" = new ] && [ ! -e c.txt ]'
git checkout -q develop

dead $two; alive; three=$pid
ok "a free copy with nothing pending is reused, up to date" '[ "$(s open $three)" = "$C" ] && [ "$(git -C "$C" rev-parse HEAD)" = "$(git rev-parse develop)" ]'
echo wip > "$C/d.txt"; dead $three; alive; four=$pid
C2=$(s open $four)
ok "a copy with pending work is not reused" '[ -n "$C2" ] && [ "$C2" != "$C" ]'
ok "drop --force removes it and keeps the dependencies" 's drop 1 --force >/dev/null && [ ! -e "$C" ] && [ -d node_modules/dep ] && [ -f .scratch/f/spec.md ] && ! git rev-parse -q --verify session/1 >/dev/null'
dead $one; dead $four
ok "no live session left: back in main" '[ -z "$(s open $$)" ]'

# clozpi: only the launch moves to the copy
mkdir -p "$T/h/.cloz-pi/runtime/node_modules/.bin"; printf '#!/bin/sh\npwd\n' > "$T/h/.cloz-pi/runtime/node_modules/.bin/pi"; chmod +x "$T/h/.cloz-pi/runtime/node_modules/.bin/pi"
z() { HOME=$T/h "$R/pi/bin/clozpi" --all "$@" 2>/dev/null; }
rm -rf "$D/sessions"
ok "clozpi alone runs in main" '[ "$(z)" = "$M" ]'
mkdir -p sub; touch sub/f; git add sub; git commit -qm sub
alive; s open $pid >/dev/null
ok "clozpi with a live session runs in the copy, same subfolder" 'o=$(cd sub && z) && [[ $o == "$D"/copies/*/repo/sub ]]'
ok "clozpi -p, subcommands and --print-env do not move" '[ "$(z -p hi)" = "$M" ] && [ "$(HOME=$T/h "$R/pi/bin/clozpi" list)" = "$M" ] && ! HOME=$T/h "$R/pi/bin/clozpi" --print-env | grep -q copies'
# review findings of 01-session-copy
rm -rf "$D/sessions"; alive; a=$pid; alive; b=$pid; s open $a >/dev/null; C=$(s open $b)
git -C "$C" checkout -q -b elsewhere; before=$(git rev-parse elsewhere); echo x > "$C/off.txt"
ok "no auto commit off the session branch, and it says so" '! o=$(cd "$C" && s commit 2>&1) && echo "$o" | grep -q "elsewhere" && [ "$(git -C "$C" rev-parse HEAD)" = $before ]'
rm "$C/off.txt"
ok "up refuses a copy that is off its session branch" '! o=$(cd "$C" && s up 2>&1) && echo "$o" | grep -q "elsewhere"'
n=$(basename "$(dirname "$C")"); git -C "$C" checkout -q "session/$n"
printf '.env\nconf\n' >> .gitignore; git commit -qam ignore; git -C "$C" merge -q --ff-only develop
echo MINE > .env; echo MINE > conf; echo COPY > "$C/.env"; mkdir "$C/conf"; echo COPY > "$C/conf/x"
git -C "$C" add -f .env conf/x; git -C "$C" commit -qm unignored; before=$(git rev-parse develop)
ok "up never overwrites an ignored file of main" '! o=$(s up $n 2>&1) && echo "$o" | grep -q "\.env" && echo "$o" | grep -q conf && [ "$(cat .env conf)" = "$(printf "MINE\nMINE")" ] && [ "$(git rev-parse develop)" = $before ]'
git checkout -q other
ok "same when the base is not checked out" '! s up $n >/dev/null 2>&1 && [ "$(git rev-parse develop)" = $before ]'
git checkout -q develop; rm .env conf
ok "up goes through once the files are out of the way" 's up $n >/dev/null && [ "$(cat .env)" = COPY ]'
dead $b; git rm -q --cached .env; git commit -qm untrack; echo z > z.txt; git add z.txt; echo KEEP > "$C/later"; echo later >> "$(git rev-parse --git-path info/exclude)"
echo BASE > later; git add -f later; git commit -qm later; alive; b=$pid; C3=$(s open $b)
ok "reusing a copy never overwrites its ignored files" '[ "$(cat "$C/later")" = KEEP ] && [ -n "$C3" ] && [ "$C3" != "$C" ]'
alive; c=$pid; C4=$(s open $c); dead $b; dead $c; low=$(printf '%s\n%s\n' "$C3" "$C4" | sort -V | head -1); high=$(printf '%s\n%s\n' "$C3" "$C4" | sort -V | tail -1)
rm "$C/later"; s drop $n --force >/dev/null; s drop "$(basename "$(dirname "$low")")" --force >/dev/null; alive; b=$pid
ok "a free copy after a gap is reused" '[ "$(s open $b)" = "$high" ]'
ok "clozpi: a flag inside a prompt is not a flag" 'o=$(z "use mkdir -p x") && [[ $o == "$D"/copies/* ]]'
# 03-up-secrets: nothing with a credential goes up
rm -rf "$D/sessions"; for d in "$D"/copies/*/; do s drop "$(basename "$d")" --force >/dev/null; done
alive; a=$pid; alive; b=$pid; s open $a >/dev/null; C=$(s open $b); n=$(basename "$(dirname "$C")")
K=AKIA$(printf 'Z%.0s' {1..16}); before=$(git rev-parse develop)
echo "key = $K" > "$C/cfg file.txt"
ok "up refuses a credential: names the file and the rule, not the value, base unmoved" '! o=$(s up $n 2>&1) && [[ $o == *"cfg file.txt"* && $o == *secrets.rule* && $o != *$K* ]] && [ "$(git rev-parse develop)" = $before ]'
echo clean > "$C/cfg file.txt"
ok "nor when only an earlier commit of the copy has it" '! o=$(s up $n 2>&1) && [[ $o == *"cfg file.txt"* && $o != *$K* ]] && [ "$(git rev-parse develop)" = $before ]'
git checkout -q other
ok "same when the base is not checked out" '! s up $n >/dev/null 2>&1 && [ "$(git rev-parse develop)" = $before ]'
git checkout -q develop
ok "a check that cannot run blocks" '! CLOZ_RULES=$T/none s up $n >/dev/null 2>&1 && [ "$(git rev-parse develop)" = $before ]'
git -C "$C" reset -q --soft "$(git -C "$C" merge-base develop HEAD)"
ok "the fix the message gives works: a clean push up goes through" 's up $n >/dev/null && [ "$(git show "develop:cfg file.txt")" = clean ]'
echo "key = $K" > old.txt; git add old.txt; git commit -qm old; echo m > m.txt; git add m.txt; git commit -qm m
echo c > "$C/c2.txt"; (cd "$C" && s commit); git -C "$C" merge -q --no-edit develop
ok "a credential the base already had does not block, even through a merge into the copy" 's up $n >/dev/null && [ "$(git show develop:c2.txt)" = c ]'
[ $fail = 0 ]
