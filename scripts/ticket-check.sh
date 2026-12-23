#!/usr/bin/env bash
# ticket-check.sh [ticket-file|issues-dir|feature-name]... -> exit 0 when every ticket looks like the output of /to-tickets, else 6 with one reason per line.
# Deterministic gate for "workers only execute real tickets". Used by cloz-spawn (before any gate or pane) and by the orchestrator
# right after /to-tickets. It checks SHAPE, not quality. A ticket is valid when:
#   1. it is a file named NN-*.md under .scratch/<feature>/issues/ (the layout /to-tickets writes for local files)
#   2. it has a "Blocked by" line (a ticket may say "None (can start immediately)", but it must declare its edges)
#   3. it has at least one acceptance criterion checkbox ("- [ ]" or "- [x]")
#   4. spec.md exists in the parent of issues/ (.scratch/<feature>/spec.md)
#   5. spec and tickets were approved by the human: .scratch/<feature>/.approved has both lines (cloz-phase approve)
# Escape hatch for a deliberate exception: CLOZ_ANY_TICKET=1 (prints a warning, exits 0). Never set it by habit.
# The logic is lib/ticket-check.mts, run by Node directly (no build step).
exec node "$(dirname "$(readlink -f "$0")")/lib/run-ts.mjs" ticket-check.mts "$@"
