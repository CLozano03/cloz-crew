# Pure helpers (no git, no state), sourced by lib.sh, decide.sh, send.sh, status.sh.
# agent_name <task-id> -> the herdr agent name for a task-id. herdr requires [a-z][a-z0-9_-]{0,31}, but task-ids are ticket
# basenames like "01-adapter-multi-app". Rule: lowercase, other chars -> '-', prefix 't' when it does not start with a letter,
# longer than 32 -> first 27 chars + '-' + 4 digits of a checksum of the original id. A name that is already valid is returned
# unchanged, so the function is idempotent (agent_name "$(agent_name x)" == agent_name x) and old ids like t01 keep working.
# Spawned workers are named <profile>-<id> (e.g. implement-03-login) and cloz-spawn records the name in $CLOZ_DIR/agents/<id>:
# when that file exists it wins, so callers that only know the task-id (send, decide, status, await) find the agent.
agent_name() {
  local id=$1 n h
  if [ -n "${CLOZ_DIR:-}" ] && [ -s "$CLOZ_DIR/agents/$id" ]; then cat "$CLOZ_DIR/agents/$id"; return; fi
  n=$(printf %s "$id" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9_-]/-/g')
  case $n in [a-z]*) ;; *) n="t$n";; esac
  if [ ${#n} -gt 32 ]; then
    h=$(printf %s "$id" | cksum | cut -d' ' -f1); h=${h: -4}
    n="${n:0:27}-$h"
  fi
  printf %s "$n"
}
