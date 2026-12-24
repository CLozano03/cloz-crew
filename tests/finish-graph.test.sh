#!/usr/bin/env bash
# The graph engine (graph-engine/01): the old engine's finish tests, unmodified, with CLOZ_TEST_ENGINE=graph. Run: tests/finish-graph.test.sh
. "$(dirname "$0")/env.sh"
cd "$(dirname "$0")/.." || exit 1
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
for t in finish finish-errors review-merge-gate; do
  ok "$t with the graph" 'CLOZ_TEST_ENGINE=graph bash tests/$t.test.sh > "$T/$t" 2>&1 || { grep "^FAIL" "$T/$t"; false; }'
done
ok "the graph is drawn from the code" 'scripts/finish.sh --draw | grep -q "judge_review -.-> merge_approved"'
# a copy of the scripts with nothing installed
cp -r scripts rules profiles "$T/"; rm -rf "$T/scripts/lib/graph/node_modules"; git init -q "$T/repo"
o=$(cd "$T/repo" && export CLOZ_HOME=$T/home && . "$T/scripts/lib.sh" && echo 'STATUS: FAIL' > "$CLOZ_DIR/inbox/a.md" && CLOZ_TEST_ENGINE=graph "$T/scripts/finish.sh" a 2>&1)
ok "LangGraph missing: says how to install it" 'grep -q "LangGraph is not installed.*npm ci --ignore-scripts" <<<"$o"'
exit $fail
