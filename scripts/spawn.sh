#!/usr/bin/env bash
# spawn.sh [--force] [--workspace <label>] <role> <skill> <task-id> <ticket-file> -> launches a worker in a new herdr pane.
# Worker is bound to ONE skill + ONE ticket; it answers via $CLOZ_DIR/inbox/<task-id>.md (outside the repo)
# The logic is lib/spawn.mts, run by Node directly (no build step).
here=$(dirname "$(readlink -f "$0")")
case "${1:-}" in
  --drain) exec "$here/queue.sh" drain ;;   # launch queued spawns while the gates allow
  --queue) exec "$here/queue.sh" list ;;
esac
exec node "$here/lib/run-ts.mjs" spawn.mts "$@"
