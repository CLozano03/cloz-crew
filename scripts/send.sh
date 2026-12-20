#!/usr/bin/env bash
# send.sh [--now|--after] <agent-name> <message>  -> agent-to-agent message (short; long content goes in a $CLOZ_DIR file, send the path)
# Live pi worker (fresh $CLOZ_DIR/steer/<agent>/.alive) -> mailbox, delivered by worker-mailbox.ts. Anything else -> herdr agent prompt.
#   (default) steer: lands after the running tool | --after: follow-up, after the turn | --now: abort the running tool/turn, then deliver
set -euo pipefail
mode=steer
while [ $# -gt 0 ]; do case "$1" in --now) mode=now; shift;; --after) mode=after; shift;; --) shift; break;; *) break;; esac; done
[ $# -ge 2 ] || { echo "usage: send.sh [--now|--after] <agent> <message>" >&2; exit 2; }
here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
. "$here/lib/names.sh"; . "$here/lib/msglog.sh"
if [ -z "${CLOZ_DIR:-}" ]; then CLOZ_DIR=$(cd "$PWD" && . "$here/lib.sh" >/dev/null 2>&1 && printf %s "$CLOZ_DIR") || CLOZ_DIR=; fi
agent=$(agent_name "$1"); shift; msg="$*" # accepts a task-id or an agent name
sender=${HERDR_AGENT_NAME:-orchestrator}
# decide.sh notify sets CLOZ_MSG_REF: the answer line already exists, so no new send line; reads are logged as kind decision
kind=send; [ -z "${CLOZ_MSG_REF:-}" ] || kind=decision; [ -n "${CLOZ_MSG_REF:-}" ] || msglog "$sender" "$agent" send "$msg"
alive="${CLOZ_DIR:+$CLOZ_DIR/steer/$agent/.alive}"
if [ -n "$alive" ] && [ -f "$alive" ] && [ $(( $(date +%s) - $(stat -c %Y "$alive") )) -lt "${CLOZ_ALIVE_TTL:-15}" ]; then
  d="$CLOZ_DIR/steer/$agent"; f="$(date +%s%3N)-$mode.md"
  printf '[from %s] %s\n' "${HERDR_AGENT_NAME:-orchestrator}" "$msg" > "$d/.$f.tmp" && mv "$d/.$f.tmp" "$d/$f"
  echo "queued $f" # stays pending in messages.jsonl until the worker picks it up
  exit 0
fi
[ "$mode" = steer ] || echo "warning: $agent has no live mailbox; --$mode unsupported, sending plain" >&2
herdr agent prompt "$agent" "[from ${HERDR_AGENT_NAME:-orchestrator}] $msg" >/dev/null
msglog "$sender" "$agent" "$kind" "$msg" "${CLOZ_MSG_REF:-}" read # herdr prompt = delivered
