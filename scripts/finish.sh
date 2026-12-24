#!/usr/bin/env bash
# finish.sh <task-id> -> post-report handling for one worker whose inbox report exists: prints the report, mirrors it to
# Jira, records usage, closes the pane. Shared by cloz-await (blocking) and the clozpi crew-inbox extension (push).
# Idempotent per report version: a second call for an unchanged report prints nothing (mtime marker in $CLOZ_DIR/done).
# Also: --dead <id> | --orphans | --orphan <id> | --accept <id> <commit> <report-version> | --nolaunch <review-id> <exit> | --nofix <fix-id> <why>.
# --draw prints the graph (mermaid). CLOZ_TEST_ENGINE=graph (tests only) runs a report through it (lib/graph/flow.mts).
# One run per task at a time ($CLOZ_DIR/locks/<id>). The logic is lib/finish.mts, run by Node directly (no build step).
exec node "$(dirname "$(readlink -f "$0")")/lib/run-ts.mjs" finish.mts "$@"
