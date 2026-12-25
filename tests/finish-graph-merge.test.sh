#!/usr/bin/env bash
# The graph engine: only approved work is merged, and same-name tickets (graph-engine/04, 05). Run: tests/finish-graph-merge.test.sh
. "$(dirname "$0")/finish-graph.setup.sh"
# graph-engine/05: ticket 01-w in two repos at once (one CLOZ_HOME), each with features a then b, through review to merge.
# Two features of one repo never have 01-w live together: its state is keyed by the bare id.
same() ( # $1 = repo
  R=$PWD; report() { printf 'STATUS: %s\nCHECKS: x\n' "$2" > "$CLOZ_DIR/inbox/$1.md"; }
  unset CLOZ_DIR CLOZ_ORCH_DIR; export CLOZ_HOME=$T/names CLOZ_JEVOS_CMD=/bin/true CLOZ_SPAWN_CMD=/bin/true CLOZ_TEST_ENGINE=graph
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t PATH="$T/noherdr:$PATH"
  git init -qb develop "$T/$1" && cd "$T/$1" && git commit -qm i --allow-empty || exit 1
  . "$R/scripts/lib.sh"; mkdir -p "$CLOZ_DIR"/{meta,tickets}
  echo '{"profile":"implement","skill":"cloz-implement"}' > "$CLOZ_DIR/meta/01-w.json"
  for f in a b; do
    mkdir -p .scratch/$f/issues; printf '# 01\n- [ ] x\n' > .scratch/$f/issues/01-w.md
    rm -f "$CLOZ_DIR"/{inbox,done}/01-w{,-review}{,.md} # as cloz-spawn archives the previous run's
    echo "$PWD/.scratch/$f/issues/01-w.md" > "$CLOZ_DIR/tickets/01-w"
    p=$("$R/scripts/wt.sh" new $f 01-w | tail -1); echo $1-$f > "$p/$1-$f.txt"
    report 01-w DONE; "$R/scripts/finish.sh" 01-w >/dev/null || exit 1
    git cat-file -e feat/$f:$1-$f.txt 2>/dev/null && exit 1 # not before its review
    report 01-w-review DONE; "$R/scripts/finish.sh" 01-w-review >/dev/null || exit 1
  done
  [ "$(git ls-tree --name-only feat/a)" = $1-a.txt ] && [ "$(git ls-tree --name-only feat/b)" = $1-b.txt ] || exit 1
  node -e 'const {DatabaseSync}=require("node:sqlite");for(const r of new DatabaseSync(process.argv[1]).prepare("select distinct thread_id t from checkpoints order by 1").all())console.log(r.t)' "$CLOZ_DIR/langgraph.db" 2>/dev/null |
    diff - <(printf '%s|%s|01-w\n' "$PWD" a "$PWD" b)
)
mkdir "$T/noherdr"; printf '#!/bin/sh\nexit 1\n' > "$T/noherdr/herdr"; chmod +x "$T/noherdr/herdr"
same r1 > "$T/r1.out" 2>&1 & p1=$!; same r2 > "$T/r2.out" 2>&1 & p2=$!
ok "same ticket name in two repos at once and two features: each merged into its own, one thread each" 'wait $p1; a=$?; wait $p2 && [ $a = 0 ] || { cat "$T"/r?.out; false; }'
# a copy of the scripts with nothing installed
cp -r scripts rules profiles "$T/"; rm -rf "$T/scripts/lib/graph/node_modules"; git init -q "$T/repo"
o=$(cd "$T/repo" && export CLOZ_HOME=$T/home && . "$T/scripts/lib.sh" && echo 'STATUS: FAIL' > "$CLOZ_DIR/inbox/a.md" && CLOZ_TEST_ENGINE=graph "$T/scripts/finish.sh" a 2>&1)
ok "LangGraph missing: says how to install it" 'grep -q "LangGraph is not installed.*npm ci --ignore-scripts" <<<"$o"'
# Kill the finish that merges before its operation $2, the worker then reports FAIL: a kill that left it unmerged must keep it so.
# $1 = tidy (merges at once) | implement (merges when its review approves). Returns 0 when finish was not killed any more.
cut() (
  W=$T/$1-$2; fixture "$1"; id=01-w
  if [ "$1" = implement ]; then "$R/scripts/finish.sh" 01-w >/dev/null 2>&1; id=01-w-review; report $id DONE; fi
  # the outer redirect swallows bash's "Killed"
  { CRASH_AT=$2 NODE_OPTIONS=--import=$R/tests/graph-crash.mjs "$R/scripts/finish.sh" $id >/dev/null 2>&1; rc=$?; } 2>/dev/null
  [ $rc = 137 ] || exit 0
  merged && exit 1
  sleep 1.1; report 01-w FAIL; "$R/scripts/finish.sh" 01-w >/dev/null 2>&1 || echo "$1: killed at $2, the restart failed" >> "$T/stale"
  merged && echo "$1: killed at $2, merged after the FAIL report" >> "$T/stale"
  exit 1
)
# The world changes between a kill and the restart: approved work is being merged, finish dies before operation $2, then
# $1 = held (an approved fix of 01-w; 01-w reports FAIL) | dropped (the same; 01-w is dropped) | running (01-w is launched again).
moved() (
  W=$T/$1-$2; fixture implement
  fin() { "$R/scripts/finish.sh" "$1" >/dev/null 2>&1; }
  fin 01-w; id=01-w; f=w.txt
  if [ $1 != running ]; then
    report 01-w-review FAIL; fin 01-w-review
    id=$(ls "$CLOZ_DIR/fixof"); f=f.txt; echo '{"profile":"implement","skill":"cloz-implement"}' > "$CLOZ_DIR/meta/$id.json"
    p=$("$R/scripts/wt.sh" new b "$id" | tail -1); echo f > "$p/$f"; report "$id" DONE; fin "$id"
  fi
  report "$id-review" DONE
  { CRASH_AT=$2 NODE_OPTIONS=--import=$R/tests/graph-crash.mjs "$R/scripts/finish.sh" "$id-review" >/dev/null 2>&1; rc=$?; } 2>/dev/null
  [ $rc = 137 ] || exit 0
  git cat-file -e "feat/b:$f" 2>/dev/null && exit 1
  case $1 in
    held) sleep 1.1; report 01-w FAIL; fin 01-w ;; # versions are whole seconds
    dropped) "$R/scripts/wt.sh" drop 01-w --force >/dev/null 2>&1 ;;
    running) mkdir -p "$CLOZ_DIR/panes"; echo p > "$CLOZ_DIR/panes/$id" ;;
  esac
  fin "$id-review"
  git cat-file -e "feat/b:$f" 2>/dev/null && echo "$1: killed at $2, merged anyway" >> "$T/stale"
  exit 1
)
for kase in tidy implement; do
  ok "$kase: a report rewritten after a kill is never overtaken by the old merge" 'sweep cut $kase && ! grep "^$kase:" "$T/stale" 2>/dev/null'
done
for kase in held dropped running; do
  ok "fix approved, finish killed, the world changes ($kase): the restart does not merge" 'sweep moved $kase && ! grep "^$kase:" "$T/stale" 2>/dev/null'
done
# graph-engine/04: a second report during the review, not handled yet when the old review approves: nothing is merged,
# and that report gets what it asks for. $1 = DONE | FAIL
second() (
  W=$T/second-$1; fixture implement; fin() { "$R/scripts/finish.sh" "$1" >/dev/null 2>&1; }
  fin 01-w; sleep 1.1; report 01-w "$1"; report 01-w-review DONE; fin 01-w-review
  merged && exit 1
  fin 01-w; merged && exit 1
  [ "$1" = FAIL ] && { [ "$(sed -n 2p "$CLOZ_DIR/review/01-w")" = held ]; exit; }
  report 01-w-review DONE; fin 01-w-review; merged
)
for s in DONE FAIL; do ok "a second report ($s) not handled yet: the old approval merges nothing" 'second $s'; done
exit $fail
