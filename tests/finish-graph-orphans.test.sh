#!/usr/bin/env bash
# cloz-finish: recovery by `finish.sh --orphans` and --dead (graph-engine/07, 14). Run: tests/finish-graph-orphans.test.sh
. "$(dirname "$0")/finish-graph.setup.sh"
# graph-engine/07: the orchestrator's periodic recovery is `finish.sh --orphans`. Self-contained, with its own fixture.
# $1 = dir, $2 = profile: ticket 01-w of feature f, done in its worktree, report not handled yet. Leaves the shell in the repo.
rfix() {
  W=$1 R=$PWD; export HOME=$W CLOZ_HOME=$W/home CLOZ_DIR=$W/home/state CLOZ_ORCH_DIR=$W/home/state CLOZ_JEVOS_CMD=/bin/true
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
# the orchestrator's session asks for it on start, with nothing in review, and does not cut it before wt.sh's own limits
cat > "$T/session.mjs" <<'EOF'
const { default: crewInbox } = await import(process.argv[2]);
const on = {}, calls = [];
crewInbox({ events: { on: () => () => {}, emit() {} }, registerCommand() {}, on: (e, f) => (on[e] = f), sendMessage() {},
  exec: async (_, args, o) => (calls.push(`${args.join(" ")} ${o?.timeout}`), { code: 0, stdout: args[1].includes("lib.sh") ? process.argv[3] : "" }) });
await on.session_start({}, { cwd: ".", ui: {} });
await new Promise((r) => setTimeout(r, 5000)); // one tick
console.log(calls.map((c) => /finish\.sh --orphans (\d+)$/.exec(c)?.[1]).find(Boolean));
process.exit();
EOF
session() { HERDR_ENV=1 CLOZ_WORKER= node "$T/session.mjs" "$PWD/pi/extensions/crew-inbox.ts" "$T/empty"; }
# a turn wait (600 s) and two git steps (300 s each)
ok "a session recovers on start, with a time limit above wt.sh's" '[ "$(session)" -ge 1200000 ]'
# 01-w's report is there and already handled
handled() { mkdir -p "$CLOZ_DIR/done"; date -r "$CLOZ_DIR/inbox/01-w.md" +%s > "$CLOZ_DIR/done/01-w"; }
# graph-engine/20: a worker that ended $1 with no commits of its own, its branch synced with feat/f, is not merged
unfinished() (
  rfix "$T/unf-$1" tidy; rm "$wpath/w.txt"; rrep 01-w "$1"; [ "$1" != DONE ] || echo 'STATUS: DONE' > "$CLOZ_DIR/inbox/01-w.md"
  git checkout -q feat/f; echo other > other; git add other; git commit -qm other; git checkout -q develop; git -C "$wpath" merge -q feat/f
  orphans; orphans; ! grep -q '^MERGED' "$W/recovered" && [ -f "$CLOZ_DIR/wt/01-w.env" ] && [ -d "$wpath" ]
)
ok "BLOCKED with no commits, synced: not announced as merged, worktree kept" 'unfinished BLOCKED'
ok "so is FAIL" 'unfinished FAIL'
ok "so is a DONE without evidence" 'unfinished DONE'
# graph-engine/14 review: --orphans commits nothing. A stopped fix of 01-w with unsaved work, nothing merged:
(rfix "$T/dirty" implement; mkdir -p "$CLOZ_DIR/fixof"; echo 01-w > "$CLOZ_DIR/fixof/02-fix-w"; handled; : > "$CLOZ_DIR/done/02-fix-w"
 p=$("$R/scripts/wt.sh" new f 02-fix-w | tail -1); echo half > "$p/half.txt"; head=$(git -C "$p" rev-parse HEAD); w=$(git -C "$wpath" rev-parse HEAD)
 orphans; [ "$(git -C "$p" rev-parse HEAD)" = "$head" ] && [ "$(git -C "$wpath" rev-parse HEAD)" = "$w" ] && [ -f "$p/half.txt" ] && [ -f "$wpath/w.txt" ]); rc=$?
ok "--orphans leaves unsaved work of a stopped fix and ticket uncommitted" '[ $rc = 0 ]'
# ... and the ticket a fix fixes is swept under its own lock, not the fix's
(rfix "$T/lock" implement; mkdir -p "$CLOZ_DIR"/{fixof,locks}; echo 01-w > "$CLOZ_DIR/fixof/02-fix-w"; handled
 git -C "$wpath" add w.txt; git -C "$wpath" commit -qm w; git checkout -q feat/f; git merge -q --no-ff -m m cloz/f/01-w; git checkout -q develop
 flock "$CLOZ_DIR/locks/01-w" sleep 3 & sleep 0.5; orphans & sleep 2; [ -f "$CLOZ_DIR/wt/01-w.env" ] || exit 1; wait; [ ! -f "$CLOZ_DIR/wt/01-w.env" ]); rc=$?
ok "the ticket a fix fixes is swept under its own lock" '[ $rc = 0 ]'
# graph-engine/20: without LangGraph --orphans fails, crew-inbox says so, and the old engine notice waits
(rfix "$T/nolg" tidy; mkdir -p "$CLOZ_DIR/review"; echo abc > "$CLOZ_DIR/review/09-old"
 cp -r "$R/scripts" "$W/scripts"; rm -rf "$W/scripts/lib/graph/node_modules"
 ! "$W/scripts/finish.sh" --orphans > "$W/out" 2>&1 && grep -q 'LangGraph is not installed' "$W/out" || exit 1
 "$W/scripts/finish.sh" 01-w >> "$W/out" 2>&1; ! grep -q 'OLD ENGINE' "$W/out" && orphans && grep -q '^OLD ENGINE WORK: 09-old ' "$W/recovered"); rc=$?
ok "without LangGraph --orphans fails and the old engine notice is not used up" '[ $rc = 0 ]'
cat > "$T/shown.mjs" <<'EOF'
const { default: crewInbox } = await import(process.argv[2]);
const on = {}, sent = [];
crewInbox({ events: { on: () => () => {}, emit() {} }, registerCommand() {}, on: (e, f) => (on[e] = f), sendMessage: (m) => sent.push(m.content),
  exec: async (_, args) => args.includes("--orphans") ? { code: 1, stdout: "", stderr: "cloz: LangGraph is not installed" }
    : { code: 0, stdout: args[1].includes("lib.sh") ? process.argv[3] : "" } });
await on.session_start({}, { cwd: ".", ui: {} });
await new Promise((r) => setTimeout(r, 5000)); // one tick
console.log(sent.join("\n"));
process.exit();
EOF
shown() { HERDR_ENV=1 CLOZ_WORKER= node "$T/shown.mjs" "$PWD/pi/extensions/crew-inbox.ts" "$T/empty"; }
ok "crew-inbox shows a failed --orphans" 'shown | grep -q "LangGraph is not installed"'
exit $fail
