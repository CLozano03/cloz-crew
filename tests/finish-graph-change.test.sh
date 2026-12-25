#!/usr/bin/env bash
# The graph engine: its contract and what a paused ticket does when the graph changes under it. Run: tests/finish-graph-change.test.sh
. "$(dirname "$0")/finish-graph.setup.sh"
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
(W=$T/once; fixture implement; "$R/scripts/finish.sh" 01-w >/dev/null 2>&1; broken "$W"; report 01-w-review DONE
 for i in 01-w-review 01-w 01-w-review; do "$W/copy/scripts/finish.sh" $i >/dev/null 2>&1; done; asked > "$W/asked")
ok "asks once: a handled report run again does not ask a second time" '[ "$(cat "$T/once/asked")" = 1 ]'
(W=$T/two; fixture implement; fin() { "$1/scripts/finish.sh" 01-w >/dev/null 2>&1; sleep 1.1; report 01-w FAIL; }
 mkdir -p "$CLOZ_DIR/tickets"; other() { echo "$W/repo/.scratch/$1/issues/01-w.md" > "$CLOZ_DIR/tickets/01-w"; }
 fin "$R"; other a; fin "$R"; broken "$W"; other b; fin "$W/copy"; other a; fin "$W/copy"; asked > "$W/asked")
ok "same ticket name in two features: each is asked about" '[ "$(cat "$T/two/asked")" = 2 ]'
(W=$T/thread; fixture tidy; "$R/scripts/finish.sh" 01-w >/dev/null 2>&1
 node -e 'const {DatabaseSync}=require("node:sqlite");for(const r of new DatabaseSync(process.argv[1]).prepare("select distinct thread_id t from checkpoints").all())console.log(r.t)' "$CLOZ_DIR/langgraph.db" 2>/dev/null > "$T/threads")
ok "same ticket name in two features: the thread is the worktree's" 'grep -q "|b|01-w$" "$T/threads"'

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
exit $fail
