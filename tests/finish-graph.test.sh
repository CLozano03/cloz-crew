#!/usr/bin/env bash
# The graph engine (graph-engine/01): the old engine's finish tests, unmodified, with CLOZ_TEST_ENGINE=graph. Run: tests/finish-graph.test.sh
. "$(dirname "$0")/env.sh"
cd "$(dirname "$0")/.." || exit 1
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; fail=0
# the caller's cloz state is never reached, not even by a line that runs before fixture
export HOME=$T CLOZ_HOME=$T/home CLOZ_DIR=$T/home/state CLOZ_ORCH_DIR=$T/home/state
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
for t in finish finish-errors review-merge-commit review-merge-gate review-merge-names autofix autofix-once review-merge-fix \
  review-merge-orphans queue heartbeat blocked-path; do
  CLOZ_TEST_ENGINE=graph bash tests/$t.test.sh > "$T/$t" 2>&1 & pid[${#pid[@]}]=$!
done; n=0
for t in finish finish-errors review-merge-commit review-merge-gate review-merge-names autofix autofix-once review-merge-fix \
  review-merge-orphans queue heartbeat blocked-path; do
  ok "$t with the graph" 'wait ${pid[n]} || { grep "^FAIL" "$T/$t"; false; }'; n=$((n+1))
done
ok "the graph is drawn from the code" 'scripts/finish.sh --draw | grep -q "judge_review -.-> merge_approved"'
# graph-engine/07: the orchestrator's periodic recovery is `finish.sh --orphans`. Self-contained, with its own fixture.
# $1 = dir, $2 = profile: ticket 01-w of feature f, done in its worktree, report not handled yet. Leaves the shell in the repo.
rfix() {
  W=$1 R=$PWD; export HOME=$W CLOZ_HOME=$W/home CLOZ_DIR=$W/home/state CLOZ_ORCH_DIR=$W/home/state CLOZ_JEVOS_CMD=/bin/true CLOZ_TEST_ENGINE=graph
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t PATH="$W/bin:$PATH" CLOZ_SPAWN_CMD=$W/bin/spawn
  unset HERDR_PANE_ID; mkdir -p "$W/bin" "$CLOZ_DIR"/{inbox,meta,orchs,panes} "$W/repo/.scratch/f/issues"
  printf '#!/bin/sh\nexit 1\n' > "$W/bin/herdr"; printf '#!/bin/sh\necho "$3" >> "%s/spawns"\necho p > "$CLOZ_DIR/panes/$3"\nmkdir -p "$CLOZ_DIR/orchs"; : > "$CLOZ_DIR/orchs/$3"\n' "$W" > "$W/bin/spawn"; chmod +x "$W"/bin/*
  cd "$W/repo" && git init -qb develop && echo a > a && git add a && git commit -qm i || exit 1
  touch .scratch/f/spec.md; printf 'spec\ntickets\n' > .scratch/f/.approved; printf '# 01\n**Blocked by:** None\n- [ ] x\n' > .scratch/f/issues/01-w.md
  echo "{\"profile\":\"$2\",\"skill\":\"cloz-implement\"}" > "$CLOZ_DIR/meta/01-w.json"; : > "$CLOZ_DIR/orchs/01-w"
  wpath=$("$R/scripts/wt.sh" new f 01-w | tail -1); echo w > "$wpath/w.txt"; rrep 01-w DONE
}
rrep() { printf 'STATUS: %s\nCHECKS: x\n' "$2" > "$CLOZ_DIR/inbox/$1.md"; }
rmerged() { git cat-file -e feat/f:w.txt 2>/dev/null; }
# finish.sh $2 killed before its operation $1; true = it was killed
rkill() { { CRASH_AT=$1 NODE_OPTIONS=--import=$R/tests/graph-crash.mjs "$R/scripts/finish.sh" "${@:2}" > "$W/killed" 2>&1; local rc=$?; } 2>/dev/null; [ $rc = 137 ]; }
orphans() { "$R/scripts/finish.sh" --orphans >> "$W/recovered" 2>&1; }
# every operation of one call: $@ $k returns 0 once nothing was killed
every() {
  local k=1 end= pids p
  while [ -z "$end" ] && [ $k -lt 200 ]; do
    pids=(); for _ in $(seq 16); do "$@" $k & pids+=($!); k=$((k+1)); done
    for p in "${pids[@]}"; do wait "$p" && end=1; done
  done
  [ -n "$end" ]
}
# every thread of the state dir is marked closed
rclosed() { node --input-type=module -e 'const [, lib, db] = process.argv; const { openSaver } = await import(lib); const s = openSaver(db);
  const t = new Set(); for await (const c of s.list({})) t.add(c.config.configurable.thread_id); if (!t.size) process.exit(1);
  for (const thread_id of t) if (!(await s.getTuple({ configurable: { thread_id } })).checkpoint.channel_values.closed) process.exit(1);' "$R/scripts/lib/graph/saver.mts" "$CLOZ_DIR/langgraph.db"; }
# $1 = tidy | implement: the finish that merges is killed before operation $2; --orphans alone ends it
resumed() (
  rfix "$T/res-$1-$2" "$1"; id=01-w
  if [ "$1" = implement ]; then "$R/scripts/finish.sh" 01-w >/dev/null 2>&1; rm "$CLOZ_DIR"/panes/*; id=01-w-review; rrep $id DONE; fi
  rkill "$2" $id || exit 0
  orphans
  { rmerged && [ ! -e "$CLOZ_DIR/wt/01-w.env" ] && [ -f "$CLOZ_DIR/done/$id" ] && rclosed; } || echo "$1: killed at $2" >> "$T/unfinished"
  exit 1
)
for kase in tidy implement; do
  ok "$kase: a finish killed mid step is ended by --orphans" 'every resumed $kase && ! grep "^$kase:" "$T/unfinished" 2>/dev/null'
done
# the world changes between the kill and the recovery: $1 = report (01-w now FAILs) | drop | relaunch
changed_after() (
  rfix "$T/chg-$1-$2" implement; "$R/scripts/finish.sh" 01-w >/dev/null 2>&1; rm "$CLOZ_DIR"/panes/*; rrep 01-w-review DONE
  rkill "$2" 01-w-review || exit 0
  rmerged && exit 1
  case $1 in
    report) sleep 1.1; rrep 01-w FAIL;;
    drop) "$R/scripts/wt.sh" drop 01-w --force >/dev/null 2>&1;;
    relaunch) rm "$CLOZ_DIR/inbox/01-w.md" "$CLOZ_DIR/done/01-w" 2>/dev/null; echo p > "$CLOZ_DIR/panes/01-w";;
  esac
  : > "$W/spawns"; orphans; orphans
  rmerged && echo "$1: killed at $2, merged" >> "$T/wrong"
  [ $1 = report ] || ! grep -qx 01-w "$W/spawns" || echo "$1: killed at $2, relaunched the ticket" >> "$T/wrong"
  [ $1 != drop ] || ! grep -q . "$W/spawns" || echo "$1: killed at $2, launched $(cat "$W/spawns")" >> "$T/wrong"
  exit 1
)
for kase in report drop relaunch; do
  ok "killed, then the world changes ($kase): recovery merges and relaunches nothing" 'every changed_after $kase && ! grep "^$kase:" "$T/wrong" 2>/dev/null'
done
(rfix "$T/theirs" tidy; echo theirs > "$CLOZ_DIR/orchs/01-w"; HERDR_PANE_ID=mine orphans; rmerged && exit 1
 HERDR_PANE_ID=theirs orphans; rmerged) ; rc=$?
ok "another orchestrator's unhandled report is left to it" '[ $rc = 0 ]'
(rfix "$T/claim" tidy; printf theirs > "$CLOZ_DIR/orchs/01-w.$(node -p 'require("fs").statSync(process.argv[1]).mtimeMs' "$CLOZ_DIR/orchs/01-w").claim"
 HERDR_PANE_ID=mine orphans; rmerged && exit 1; HERDR_PANE_ID=theirs orphans; rmerged); rc=$?
ok "so is one another session claimed (spawned outside herdr)" '[ $rc = 0 ]'
# a dead worker: --dead killed before operation $1; recovery (--dead again while it has a pane, then --orphans) still tells the human
died() (
  rfix "$T/dead-$1" tidy; rm "$CLOZ_DIR/inbox/01-w.md"; echo p > "$CLOZ_DIR/panes/01-w"; touch -d '1 hour ago' "$CLOZ_DIR/panes/01-w"
  rkill "$1" --dead 01-w || exit 0
  cp "$W/killed" "$W/recovered"; [ ! -f "$CLOZ_DIR/panes/01-w" ] || "$R/scripts/finish.sh" --dead 01-w >> "$W/recovered" 2>&1
  orphans
  grep -q "^NOTIFY HUMAN: Worker 01-w died" "$W/recovered" || echo "killed at $1" >> "$T/silent"
  exit 1
)
ok "a kill while a dead worker is handled does not lose the notice" 'every died && ! cat "$T/silent" 2>/dev/null'
# the orchestrator's session asks for it on start, with nothing in review (and not with the old engine)
cat > "$T/session.mjs" <<'EOF'
const { default: crewInbox } = await import(process.argv[2]);
const on = {}, calls = [];
crewInbox({ events: { on: () => () => {}, emit() {} }, registerCommand() {}, on: (e, f) => (on[e] = f), sendMessage() {},
  exec: async (_, args) => (calls.push(args.join(" ")), { code: 0, stdout: args[1].includes("lib.sh") ? process.argv[3] : "" }) });
await on.session_start({}, { cwd: ".", ui: {} });
await new Promise((r) => setTimeout(r, 5000)); // one tick
console.log(calls.some((c) => c.endsWith("finish.sh --orphans")));
process.exit();
EOF
session() { HERDR_ENV=1 CLOZ_WORKER= CLOZ_TEST_ENGINE=$1 node "$T/session.mjs" "$PWD/pi/extensions/crew-inbox.ts" "$T/empty"; }
ok "a session recovers on start with the graph engine, not with the old one" '[ "$(session graph)" = true ] && [ "$(session "")" = false ]'
# graph-engine/14 review: --orphans commits nothing. A stopped fix of 01-w with unsaved work, nothing merged:
(rfix "$T/dirty" implement; mkdir -p "$CLOZ_DIR/fixof"; echo 01-w > "$CLOZ_DIR/fixof/02-fix-w"; mkdir -p "$CLOZ_DIR/done"; mv "$CLOZ_DIR/inbox/01-w.md" "$CLOZ_DIR/done/01-w"; : > "$CLOZ_DIR/done/02-fix-w"
 p=$("$R/scripts/wt.sh" new f 02-fix-w | tail -1); echo half > "$p/half.txt"; head=$(git -C "$p" rev-parse HEAD); w=$(git -C "$wpath" rev-parse HEAD)
 orphans; [ "$(git -C "$p" rev-parse HEAD)" = "$head" ] && [ "$(git -C "$wpath" rev-parse HEAD)" = "$w" ] && [ -f "$p/half.txt" ] && [ -f "$wpath/w.txt" ]); rc=$?
ok "--orphans leaves unsaved work of a stopped fix and ticket uncommitted" '[ $rc = 0 ]'
# ... and the ticket a fix fixes is swept under its own lock, not the fix's
(rfix "$T/lock" implement; mkdir -p "$CLOZ_DIR"/{fixof,locks}; echo 01-w > "$CLOZ_DIR/fixof/02-fix-w"; mkdir -p "$CLOZ_DIR/done"; mv "$CLOZ_DIR/inbox/01-w.md" "$CLOZ_DIR/done/01-w"
 git -C "$wpath" add w.txt; git -C "$wpath" commit -qm w; git checkout -q feat/f; git merge -q --no-ff -m m cloz/f/01-w; git checkout -q develop
 flock "$CLOZ_DIR/locks/01-w" sleep 3 & sleep 0.5; orphans & sleep 2; [ -f "$CLOZ_DIR/wt/01-w.env" ] || exit 1; wait; [ ! -f "$CLOZ_DIR/wt/01-w.env" ]); rc=$?
ok "the ticket a fix fixes is swept under its own lock" '[ $rc = 0 ]'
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
# one repo with ticket 01-w in two features, its work done in feature b: $1 = profile. Leaves the shell in the repo.
fixture() {
  export HOME=$W CLOZ_HOME=$W/home CLOZ_DIR=$W/home/state CLOZ_ORCH_DIR=$W/home/state CLOZ_JEVOS_CMD=/bin/true CLOZ_SPAWN_CMD=/bin/true CLOZ_TEST_ENGINE=graph
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t PATH="$W/bin:$PATH"
  mkdir -p "$W/bin" "$CLOZ_DIR"/{inbox,meta} "$W"/repo/.scratch/{a,b}/issues; printf '#!/bin/sh\nexit 1\n' > "$W/bin/herdr"; chmod +x "$W/bin/herdr"
  cd "$W/repo" && git init -qb develop && echo a > a && git add a && git commit -qm i || exit 1
  for f in a b; do touch .scratch/$f/spec.md; printf 'spec\ntickets\n' > .scratch/$f/.approved; printf '# 01\n**Blocked by:** None\n- [ ] x\n' > .scratch/$f/issues/01-w.md; done
  echo "{\"profile\":\"$1\",\"skill\":\"cloz-implement\"}" > "$CLOZ_DIR/meta/01-w.json"
  p=$("$R/scripts/wt.sh" new b 01-w | tail -1); echo w > "$p/w.txt"; report 01-w DONE
}
report() { printf 'STATUS: %s\nCHECKS: x\n' "$2" > "$CLOZ_DIR/inbox/$1.md"; }
merged() { git cat-file -e feat/b:w.txt 2>/dev/null; }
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
R=$PWD
# every operation, 16 at a time, until finish is not killed any more: $@ = the cut and its first argument
sweep() {
  local k=1 done_= pids p
  while [ -z "$done_" ] && [ $k -lt 200 ]; do
    pids=(); for _ in $(seq 16); do "$@" $k & pids+=($!); k=$((k+1)); done
    for p in "${pids[@]}"; do wait "$p" && done_=1; done
  done
  [ $k -gt ${MIN:-17} ] # more than one batch was killed: the injector works
}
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
(W=$T/thread; fixture tidy; "$R/scripts/finish.sh" 01-w >/dev/null 2>&1
 node -e 'const {DatabaseSync}=require("node:sqlite");for(const r of new DatabaseSync(process.argv[1]).prepare("select distinct thread_id t from checkpoints").all())console.log(r.t)' "$CLOZ_DIR/langgraph.db" 2>/dev/null > "$T/threads")
ok "same ticket name in two features: the thread is the worktree's" 'grep -q "|b|01-w$" "$T/threads"'

# graph-engine/06: events, Jira and usage rows. One finish is killed and run again; every send must end up there once.
# $1 = direct | approved | rejected | dead: leaves the ticket one finish short of its end, that finish's arguments in $last
sending() {
  W=$T/send-$1-$2; fixture "$([ $1 = direct ] && echo tidy || echo implement)"
  echo "{\"id\":\"01-w\",\"profile\":\"$([ $1 = direct ] && echo tidy || echo implement)\",\"skill\":\"cloz-implement\"}" > "$CLOZ_DIR/meta/01-w.json"
  export CLOZ_JIRA_PROJECT=P CLOZ_EVENTS=$W/events CLOZ_USAGE_LOG=$W/usage CLOZ_AUTO_FIX=0
  printf '#!/bin/sh\necho "$*" >> "%s/jira.log"\n' "$W" > "$W/bin/jira"; chmod +x "$W/bin/jira"; printf '01-w\tP-1\n' > "$CLOZ_DIR/jira.tsv"
  last=(01-w)
  case $1 in
    approved|rejected) "$R/scripts/finish.sh" 01-w >/dev/null 2>&1; echo '{"id":"01-w-review","profile":"review"}' > "$CLOZ_DIR/meta/01-w-review.json"
      report 01-w-review "$([ $1 = approved ] && echo DONE || echo FAIL)"; last=(01-w-review) ;;
    dead) mkdir -p "$CLOZ_DIR/panes"; echo p > "$CLOZ_DIR/panes/01-w"; touch -d '1 hour ago' "$CLOZ_DIR/panes/01-w"; last=(--dead 01-w) ;;
  esac
}
# one line per thing sent; decision ids differ from run to run
sends() { { jq -r '"event \(.type) \(if .type == "decision.opened" then .worker else .id end) \(.status // "")"' "$W/events"
  ls "$W/home/decisions" 2>/dev/null | grep '\.md$' | sed 's/.*/decision/'
  sed 's/^/jira /' "$W/jira.log"; jq -r '"usage \(.id)"' "$W/usage"; } 2>/dev/null | sort; }
resend() (
  sending $1 $2
  { CRASH_AT=$2 NODE_OPTIONS=--import=$R/tests/graph-crash.mjs "$R/scripts/finish.sh" "${last[@]}" >/dev/null 2>&1; rc=$?; } 2>/dev/null
  # --dead is only asked for a worker that still has its pane record (crew-inbox)
  [ $rc = 137 ] && { [ $1 != dead ] || [ -f "$CLOZ_DIR/panes/01-w" ]; } && "$R/scripts/finish.sh" "${last[@]}" >/dev/null 2>&1
  [ "$2" = 0 ] && sends > "$T/want-$1"
  diff <(sends) "$T/want-$1" >/dev/null || echo "$1: killed at $2: $(diff <(sends) "$T/want-$1" | grep '^[<>]' | tr '\n' ' ')" >> "$T/resent"
  [ $rc != 137 ]
)
for kase in direct approved rejected dead; do
  [ $kase = dead ] && MIN=1 # it does fewer than 16 things
  resend $kase 0
  ok "$kase: killed at every operation, each event, Jira send and usage row is there once" '[ -s "$T/want-$kase" ] && sweep resend $kase && ! grep "^$kase:" "$T/resent" 2>/dev/null'
done
unset MIN
# The gap: a kill after a send and before it is noted down sends it again. $1 = the send to die on: its command and a word of it.
# The fake command does the send, then kills the script that runs it and finish. Prints what ended up there twice.
gap() (
  sending direct gap-$1; real=$(command -v $1)
  printf '#!/bin/bash\n%s "$@"; rc=$?\nif [[ " $* " == *"%s"* && ! -e %s/cut ]]; then touch %s/cut; kill -9 $(ps -o ppid= $PPID) $PPID; fi\nexit $rc\n' \
    "$([ $1 = jira ] && echo "$W/bin/jira.sent" || echo "$real")" "$2" "$W" "$W" > "$W/bin/$1.cut"
  [ $1 = jira ] && mv "$W/bin/jira" "$W/bin/jira.sent"; mv "$W/bin/$1.cut" "$W/bin/$1"; chmod +x "$W/bin/$1"; hash -r
  { "$R/scripts/finish.sh" 01-w >/dev/null 2>&1; } 2>/dev/null
  "$R/scripts/finish.sh" 01-w >/dev/null 2>&1
  sends | uniq -c | awk '$1 > 1' | tr -s ' '
)
ok "gap: a kill between an event and its note repeats that event, once, and nothing else" '[ "$(gap jq worker.completed)" = " 2 event worker.completed 01-w DONE" ]'
ok "gap: a kill between a Jira send and its note repeats that send, once, and nothing else" '[ "$(gap jira move)" = " 2 jira issue move P-1 In Review --comment cloz: worker DONE" ]'
jira_down() (
  sending direct down; printf '#!/bin/sh\nexit 1\n' > "$W/bin/jira"
  "$R/scripts/finish.sh" 01-w >/dev/null 2>&1 && merged && [ -f "$CLOZ_DIR/done/01-w" ]
)
ok "Jira failing does not stop the ticket" jira_down
# the graph's names against contract.json
ok "contract: no step or state field disappeared, was renamed or is missing from it" 'node --preserve-symlinks --input-type=module -e "
import { build, State } from \"$R/scripts/lib/graph/flow.mts\"; import c from \"$R/scripts/lib/graph/contract.json\" with { type: \"json\" };
const same = (a, b) => String(a.sort()) === String(b.sort()) || (console.log(\"contract\", a, \"graph\", b), false);
process.exit(same(c.steps, Object.keys(build({}).nodes)) && same(c.state, Object.keys(State.spec)) ? 0 : 1)"'
# A ticket paused waiting for its report, then the graph changes under it: $1 = case. tests/graph-change.py edits a copy of flow.mts.
changed() ( # leaves $T/$1/{rc,out}
  W=$T/$1; fixture implement
  mkdir "$W/copy"; cp -r "$R/rules" "$R/profiles" "$W/copy/"; (cd "$R" && tar c --exclude=node_modules scripts) | tar x -C "$W/copy"
  ln -s "$R/scripts/lib/graph/node_modules" "$W/copy/scripts/lib/graph/node_modules"
  change() { python3 "$R/tests/graph-change.py" "$W/copy/scripts/lib/graph/flow.mts" "$1"; }
  # "ended": the thread runs out of steps without the mark
  if [ $1 = ended ]; then change ended || exit 1; first=$W/copy; else first=$R; fi
  report 01-w FAIL; "$first/scripts/finish.sh" 01-w >/dev/null 2>&1 || exit 1
  if [ $1 = ended ]; then cp "$R/scripts/lib/graph/flow.mts" "$W/copy/scripts/lib/graph/"; else change $1 || exit 1; fi
  sleep 1.1; report 01-w DONE
  "$W/copy/scripts/finish.sh" 01-w > "$W/out" 2>&1; echo $? > "$W/rc"
  "$W/copy/scripts/finish.sh" 01-w >/dev/null 2>&1
  ls "$W/home/decisions" 2>/dev/null | grep -c '\.md$' > "$W/asked"
  # the graph is put back, as the decision says
  cp "$R/scripts/lib/graph/flow.mts" "$W/copy/scripts/lib/graph/"
  "$W/copy/scripts/finish.sh" 01-w > "$W/restored" 2>&1; echo $? > "$W/restored.rc"
)
for k in unchanged after before field renamed removed question ended; do changed $k & done; wait
for k in unchanged after before field; do
  ok "graph changed ($k): the paused ticket goes on" '[ "$(cat "$T/$k/rc")" = 0 ] && grep -q "^IN REVIEW: 01-w" "$T/$k/out"'
done
for k in renamed removed question ended; do
  ok "graph changed ($k): fails, says so, asks once" '[ "$(cat "$T/$k/rc")" = 1 ] && grep -q "01-w cannot go on" "$T/$k/out" && [ "$(cat "$T/$k/asked")" = 1 ]'
done
for k in renamed removed question; do
  ok "graph restored ($k): the recommended option works" '[ "$(cat "$T/$k/restored.rc")" = 0 ] && grep -q "^IN REVIEW: 01-w" "$T/$k/restored" && grep -q "restore:" "$T/$k"/home/decisions/*.md'
done
ok "thread with no step left: restoring cannot help, so it is not offered" '[ "$(cat "$T/ended/restored.rc")" = 1 ] && ! grep -q "restore:" "$T"/ended/home/decisions/*.md && grep -q "old:" "$T"/ended/home/decisions/*.md'
# $1 = fixture dir: a copy of the scripts whose graph lost wait_report; the ticket was paused with the good one
broken() {
  mkdir "$1/copy"; cp -r "$R/rules" "$R/profiles" "$1/copy/"; (cd "$R" && tar c --exclude=node_modules scripts) | tar x -C "$1/copy"
  ln -s "$R/scripts/lib/graph/node_modules" "$1/copy/scripts/lib/graph/node_modules"
  python3 "$R/tests/graph-change.py" "$1/copy/scripts/lib/graph/flow.mts" renamed
}
asked() { ls "$CLOZ_DIR/../decisions" 2>/dev/null | grep -c '\.md$'; }
(W=$T/once; fixture implement; "$R/scripts/finish.sh" 01-w >/dev/null 2>&1; broken "$W"; report 01-w-review DONE
 for i in 01-w-review 01-w 01-w-review; do "$W/copy/scripts/finish.sh" $i >/dev/null 2>&1; done; asked > "$W/asked")
ok "asks once: a handled report run again does not ask a second time" '[ "$(cat "$T/once/asked")" = 1 ]'
(W=$T/two; fixture implement; fin() { "$1/scripts/finish.sh" 01-w >/dev/null 2>&1; sleep 1.1; report 01-w FAIL; }
 mkdir -p "$CLOZ_DIR/tickets"; other() { echo "$W/repo/.scratch/$1/issues/01-w.md" > "$CLOZ_DIR/tickets/01-w"; }
 fin "$R"; other a; fin "$R"; broken "$W"; other b; fin "$W/copy"; other a; fin "$W/copy"; asked > "$W/asked")
ok "same ticket name in two features: each is asked about" '[ "$(cat "$T/two/asked")" = 2 ]'
(W=$T/drop; fixture implement; "$R/scripts/finish.sh" 01-w >/dev/null 2>&1; "$R/scripts/wt.sh" drop 01-w --force >/dev/null 2>&1)
(W=$T/accept; fixture implement; "$R/scripts/finish.sh" 01-w >/dev/null 2>&1
 "$R/scripts/finish.sh" --accept 01-w "$(head -1 "$CLOZ_DIR/review/01-w")" "$(stat -c %y "$CLOZ_DIR/inbox/01-w.md" | tr -d ' ')" >/dev/null 2>&1)
# $1 = fixture dir: the saved state of its only thread, as "graph closed"
state() { node --input-type=module -e 'const { openSaver } = await import(process.argv[1] + "/saver.mts");
  const v = (await openSaver(process.argv[2]).getTuple({ configurable: { thread_id: process.argv[3] } })).checkpoint.channel_values; console.log(v.graph, v.closed)' \
  "$R/scripts/lib/graph" "$1/home/state/langgraph.db" "$(cd "$1/repo" && pwd -P)|b|01-w"; }
ok "a thread saves the graph version it started with; a merge closes it" '[ "$(state "$T/thread")" = "1 true" ]'
ok "a thread not merged stays open" '[ "$(state "$T/unchanged")" = "1 false" ]'
ok "cloz-wt drop closes the thread" '[ "$(state "$T/drop")" = "1 true" ]'
ok "a merge by --accept closes the thread" '[ "$(state "$T/accept")" = "1 true" ]'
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
