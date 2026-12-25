#!/usr/bin/env bash
# The graph engine (graph-engine/01): the old engine's finish tests, unmodified, with CLOZ_TEST_ENGINE=graph. Run: tests/finish-graph.test.sh
. "$(dirname "$0")/finish-graph.setup.sh"
for t in finish finish-errors review-merge-commit review-merge-gate review-merge-names autofix autofix-once review-merge-fix \
  review-merge-orphans queue heartbeat blocked-path; do
  CLOZ_TEST_ENGINE=graph bash tests/$t.test.sh > "$T/$t" 2>&1 & pid[${#pid[@]}]=$!
done; n=0
for t in finish finish-errors review-merge-commit review-merge-gate review-merge-names autofix autofix-once review-merge-fix \
  review-merge-orphans queue heartbeat blocked-path; do
  ok "$t with the graph" 'wait ${pid[n]} || { grep "^FAIL" "$T/$t"; false; }'; n=$((n+1))
done
ok "the graph is drawn from the code" 'scripts/finish.sh --draw | grep -q "judge_review -.-> merge_approved"'
exit $fail
