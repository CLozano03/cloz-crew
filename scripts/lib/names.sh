# Pure helpers (no git, no state), sourced by lib.sh, decide.sh, send.sh, status.sh.
# agent_name <task-id> -> the herdr agent name for a task-id. herdr requires [a-z][a-z0-9_-]{0,31}, but task-ids are ticket
# basenames like "01-adapter-multi-app". Rule: lowercase, other chars -> '-', prefix 't' when it does not start with a letter,
# longer than 32 -> first 27 chars + '-' + 4 digits of a checksum of the original id. A name that is already valid is returned
# unchanged, so the function is idempotent (agent_name "$(agent_name x)" == agent_name x) and old ids like t01 keep working.
agent_name() {
  local id=$1 n h
  n=$(printf %s "$id" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9_-]/-/g')
  case $n in [a-z]*) ;; *) n="t$n";; esac
  if [ ${#n} -gt 32 ]; then
    h=$(printf %s "$id" | cksum | cut -d' ' -f1); h=${h: -4}
    n="${n:0:27}-$h"
  fi
  printf %s "$n"
}
