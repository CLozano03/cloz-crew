#!/usr/bin/env bash
# The graph engine (graph-engine/09): cloz-status, cloz-web and the events the dashboard ingests show the same with both engines,
# after every step. Run: tests/finish-graph-status.test.sh
. "$(dirname "$0")/finish-graph.setup.sh"
# what the human sees now. Clock times are the only thing blanked: both engines run in the same path.
snap() {
  echo "== $1"; "$R/scripts/status.sh" b --detail 2>&1; "$R/scripts/status.sh" b --json 2>&1
  # importing web.py starts its server: any free port, and it does not serve
  CLOZ_WEB_PORT=0 timeout 30 python3 -c 'import json,sys,http.server as h; h.ThreadingHTTPServer.serve_forever=lambda s: None
sys.path.insert(0, sys.argv[1]); import web; print(json.dumps(web.state(), sort_keys=True))' "$R/scripts/lib" 2>/dev/null
  [ ! -f "$CLOZ_HOME/events.jsonl" ] || jq -cS 'del(.ts)' "$CLOZ_HOME/events.jsonl"
}
finish() { "$R/scripts/finish.sh" "$1" >>"$W/out" 2>&1; snap "finish $1"; }
work() { local p; p=$("$R/scripts/wt.sh" new b "$1" | tail -1); echo "$1" > "$p/$1.txt"; report "$1" DONE; snap "work $1"; }
# $1 = engine, $2 = approved | direct | fix | accept
run() (
  W=$T/w; rm -rf "$W"; mkdir -p "$W"
  fixture "$([ $2 = direct ] && echo tidy || echo implement)" >/dev/null 2>&1
  export CLOZ_TEST_ENGINE=$([ $1 = graph ] && echo graph) CLOZ_SPAWN_CMD=$W/spawn
  printf '#!/bin/sh\necho "$3" >> %s/spawns; echo p > %s/panes/$3\n' "$W" "$CLOZ_DIR" > "$W/spawn"; chmod +x "$W/spawn"; mkdir -p "$CLOZ_DIR/panes"
  snap start; finish 01-w
  if [ $2 != direct ]; then
    report 01-w-review "$([ $2 = approved ] && echo DONE || echo FAIL)"; finish 01-w-review
  fi
  if [ $2 = fix ] || [ $2 = accept ]; then
    fix=$(grep -v -- '-review$' "$W/spawns" | tail -1); work "$fix"; finish "$fix"
    report "$fix-review" "$([ $2 = fix ] && echo DONE || echo FAIL)"; finish "$fix-review"
  fi
  if [ $2 = accept ]; then
    d=$(ls "$CLOZ_HOME/decisions" | grep '\.md$' | head -1); "$R/scripts/decide.sh" answer "${d%.md}" accept >>"$W/out" 2>&1; snap accept
  fi
  git ls-tree --name-only feat/b
)
# decision ids carry the clock and a random number
clean() { sed -E 's/[0-9]{4}-?[0-9]{2}-?[0-9]{2}[-T_ ]?[0-9:]{6,8}(\.[0-9]+)?Z?/TIME/g; s/\b1[0-9]{9}\b/TIME/g; s/(TIME-[A-Za-z0-9_-]+-review)-[0-9]+/\1-N/g'; }
for k in approved direct fix accept; do
  run old $k | clean > "$T/$k.old"; run graph $k | clean > "$T/$k.graph"
  end=$([ $k = direct ] || [ $k = approved ] && echo w.txt || echo '-fix.*\.txt')
  ok "$k: status, web and events are the same with both engines" 'diff "$T/$k.old" "$T/$k.graph" | head -20; cmp -s "$T/$k.old" "$T/$k.graph"'
  ok "$k: the scenario reached its end (merged, seen by all three)" 'tail -5 "$T/$k.old" | grep -q -- "$end" && grep -q "git.merge_completed" "$T/$k.old" && grep -q "\"state\": *\"DONE\"" "$T/$k.old"'
done
exit $fail
