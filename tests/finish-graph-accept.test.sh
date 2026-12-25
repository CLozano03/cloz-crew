#!/usr/bin/env bash
# The graph engine: accept and the automatic fix survive kills (graph-engine/03, 04, 14, 15). Run: tests/finish-graph-accept.test.sh
. "$(dirname "$0")/finish-graph.setup.sh"
# graph-engine/03: the human answered accept and finish --accept is killed before its operation $1: --orphans ends the merge
accepted() (
  W=$T/acc-$1; fixture implement
  "$R/scripts/finish.sh" 01-w >/dev/null 2>&1; report 01-w-review FAIL; CLOZ_AUTO_FIX=0 "$R/scripts/finish.sh" 01-w-review >/dev/null 2>&1
  d=$(ls "$W/home/decisions" | grep '\.md$')
  { CRASH_ONLY=--accept CRASH_AT=$1 NODE_OPTIONS=--import=$R/tests/graph-crash.mjs "$R/scripts/decide.sh" answer "${d%.md}" accept >"$W/answer" 2>&1; } 2>/dev/null
  merged && [ ! -e "$CLOZ_DIR/review/01-w" ] && exit 0 # not killed any more, or killed after the end
  "$R/scripts/finish.sh" --orphans >/dev/null 2>&1
  merged || echo "accept killed at $1: never merged" >> "$T/lost"
  exit 1
)
MIN=1
ok "a killed accept is finished by --orphans" 'sweep accepted && ! cat "$T/lost" 2>/dev/null'
# graph-engine/14: an accept that was refused (the worker is running again) is not carried out later
(W=$T/refused; fixture implement
 "$R/scripts/finish.sh" 01-w >/dev/null 2>&1; report 01-w-review FAIL; CLOZ_AUTO_FIX=0 "$R/scripts/finish.sh" 01-w-review >/dev/null 2>&1
 mkdir -p "$CLOZ_DIR/panes"; echo p > "$CLOZ_DIR/panes/01-w"; d=$(ls "$W/home/decisions" | grep '\.md$')
 "$R/scripts/decide.sh" answer "${d%.md}" accept > "$W/answer" 2>&1; rm "$CLOZ_DIR/panes/01-w"; "$R/scripts/finish.sh" --orphans >/dev/null 2>&1
 grep -q "NOT MERGED" "$W/answer" && ! merged); rc=$?
ok "a refused accept is not retried by --orphans" '[ $rc = 0 ]'
# the automatic fix: leaves the fix's review about to report $1 (the spawner writes the pane record, as spawn.sh does)
fixing() {
  fixture implement; printf '#!/bin/sh\necho p > "$CLOZ_DIR/panes/$3"\n' > "$W/bin/spawn"; chmod +x "$W/bin/spawn"; export CLOZ_SPAWN_CMD=$W/bin/spawn
  mkdir -p "$CLOZ_DIR/panes"; "$R/scripts/finish.sh" 01-w >/dev/null 2>&1; rm "$CLOZ_DIR"/panes/*; report 01-w-review FAIL
}
fixed_up() {
  "$R/scripts/finish.sh" 01-w-review >/dev/null 2>&1; fid=$(ls "$CLOZ_DIR/fixof"); rm "$CLOZ_DIR"/panes/*
  echo '{"profile":"implement","skill":"cloz-implement"}' > "$CLOZ_DIR/meta/$fid.json"
  p=$("$R/scripts/wt.sh" new b "$fid" | tail -1); echo f > "$p/f.txt"; report "$fid" DONE; "$R/scripts/finish.sh" "$fid" >/dev/null 2>&1; rm "$CLOZ_DIR"/panes/*
  report "$fid-review" "$1"
}
left() { ls "$CLOZ_DIR"/wt/*.env "$CLOZ_DIR"/review/* 2>/dev/null; }
# graph-engine/04: the same for the ticket a fix carries
(W=$T/fixpending; fixing; fixed_up DONE; sleep 1.1; report 01-w FAIL; "$R/scripts/finish.sh" "$fid-review" >/dev/null 2>&1; ! merged); rc=$?
ok "a FAIL not handled yet of the fixed ticket keeps the approved fix out" '[ $rc = 0 ]'
# graph-engine/15: a passing DONE not handled yet of the fixed ticket, with no new work: the approval merges both
(W=$T/fixsame; fixing; fixed_up DONE; sleep 1.1; report 01-w DONE; "$R/scripts/finish.sh" "$fid-review" >/dev/null 2>&1; merged && [ -z "$(left)" ]); rc=$?
ok "a DONE not handled yet of the fixed ticket, same work, does not drop the fix's approval" '[ $rc = 0 ]'
# graph-engine/15: the same for an accept
(W=$T/fixacc; fixing; fixed_up FAIL; "$R/scripts/finish.sh" "$fid-review" >/dev/null 2>&1; d=$(ls "$W/home/decisions" | grep '\.md$')
 sleep 1.1; report 01-w FAIL; "$R/scripts/decide.sh" answer "${d%.md}" accept > "$W/answer" 2>&1; grep -q "NOT MERGED" "$W/answer" && ! merged); rc=$?
ok "a FAIL not handled yet of the fixed ticket refuses accepting its fix" '[ $rc = 0 ]'
# graph-engine/15: the world changes after the review was judged and before the merge. $1 = name, $2 = what happens in between
between() (
  W=$T/between-$1; fixture implement; "$R/scripts/finish.sh" 01-w >/dev/null 2>&1
  mkdir "$W/copy"; cp -r "$R/rules" "$R/profiles" "$W/copy/"; (cd "$R" && tar c --exclude=node_modules scripts) | tar x -C "$W/copy"
  ln -s "$R/scripts/lib/graph/node_modules" "$W/copy/scripts/lib/graph/node_modules"
  sed -i 's|steps.mergeApproved(s.id, s))|(process.getBuiltinModule("node:child_process").execSync(process.env.BETWEEN!), steps.mergeApproved(s.id, s)))|' "$W/copy/scripts/lib/graph/flow.mts"
  sleep 1.1; report 01-w-review DONE; wt=$(. "$CLOZ_DIR/wt/01-w.env"; echo "$path")
  BETWEEN="W='$W'; cd '$wt' && $2 && touch '$W/ran'" "$W/copy/scripts/finish.sh" 01-w-review >/dev/null 2>&1
  [ -e "$W/ran" ] && ! merged
)
ok "a FAIL arriving just before the merge keeps the work out" 'between report "printf \"STATUS: FAIL\n\" > \"\$W/home/state/inbox/01-w.md\""'
ok "a commit landing just before the merge keeps the work out" 'between commit "echo n > n.txt && git add n.txt && git commit -qm n"'
# $1 = accept | approve, $2 = the operation the merging finish is killed before
fixcut() (
  W=$T/fix-$1-$2; fixing
  if [ $1 = accept ]; then
    fixed_up FAIL; "$R/scripts/finish.sh" "$fid-review" >/dev/null 2>&1; d=$(ls "$W/home/decisions" | grep '\.md$')
    { CRASH_ONLY=--accept CRASH_AT=$2 NODE_OPTIONS=--import=$R/tests/graph-crash.mjs "$R/scripts/decide.sh" answer "${d%.md}" accept >/dev/null 2>&1; } 2>/dev/null
    [ -n "$(left)" ]; cut=$?
  else
    fixed_up DONE
    { CRASH_AT=$2 NODE_OPTIONS=--import=$R/tests/graph-crash.mjs "$R/scripts/finish.sh" "$fid-review" >/dev/null 2>&1; rc=$?; } 2>/dev/null
    [ $rc = 137 ]; cut=$?; [ $cut = 0 ] && "$R/scripts/finish.sh" "$fid-review" >/dev/null 2>&1
  fi
  "$R/scripts/finish.sh" --orphans >/dev/null 2>&1
  { merged && [ -z "$(left)" ]; } || echo "$1: killed at $2: left $(left | sed "s|$CLOZ_DIR/||" | tr '\n' ' ')" >> "$T/untidy"
  exit $cut
)
for kase in accept approve; do
  ok "a killed $kase of a fix leaves nothing behind after --orphans" 'sweep fixcut $kase && ! grep "^$kase:" "$T/untidy" 2>/dev/null'
done
# a kill during the automatic fix: once the fix is launched, nobody is asked whether it is
fixkill() (
  W=$T/auto-$1; fixing
  { CRASH_AT=$1 NODE_OPTIONS=--import=$R/tests/graph-crash.mjs "$R/scripts/finish.sh" 01-w-review >/dev/null 2>&1; rc=$?; } 2>/dev/null
  [ $rc = 137 ] || exit 0
  ls "$CLOZ_DIR"/panes/*-fix-w >/dev/null 2>&1 || exit 1
  "$R/scripts/finish.sh" 01-w-review >/dev/null 2>&1
  [ "$(asked)" = 0 ] || echo "killed at $1: asked about a launched fix" >> "$T/refix"
  exit 1
)
ok "a kill after the fix is launched asks nothing" 'sweep fixkill && ! cat "$T/refix" 2>/dev/null'
(W=$T/nofix; fixing; "$R/scripts/finish.sh" 01-w-review >/dev/null 2>&1; fid=$(ls "$CLOZ_DIR/fixof")
 for i in 1 2; do "$R/scripts/finish.sh" --nofix "$fid" why >/dev/null 2>&1; done; asked > "$W/asked")
ok "a queued fix removed, its step run again: one question" '[ "$(cat "$T/nofix/asked")" = 1 ]'
(W=$T/nolaunch; fixture implement; "$R/scripts/finish.sh" 01-w >/dev/null 2>&1
 for i in 1 2; do "$R/scripts/finish.sh" --nolaunch 01-w-review 2 >/dev/null 2>&1; done; asked > "$W/asked")
ok "a queued review not launched, its step run again: one question" '[ "$(cat "$T/nolaunch/asked")" = 1 ]'
# one decisions dir for every repo: the same ticket and report second elsewhere is another question
(export CLOZ_HOME=$T/oncekey CLOZ_JEVOS_CMD=/bin/true; for s in r1 r2; do
   CLOZ_DIR=$T/oncekey/$s CLOZ_ONCE=$T/oncekey/$s/sent/01-w@1 "$R/scripts/decide.sh" new --from 01-w --title t --opt a --opt b >/dev/null 2>&1; done)
ok "two repos, same ticket and report second: two questions" '[ "$(ls "$T/oncekey/decisions" | grep -c "\.md$")" = 2 ]'
exit $fail
