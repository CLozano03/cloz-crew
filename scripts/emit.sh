#!/usr/bin/env bash
# emit.sh <type> [key=value ...] -> appends ONE json line to $CLOZ_EVENTS (default $CLOZ_HOME/events.jsonl, shared by all projects).
# Event log (cloz-usage-log score and others read it): {ts,type,project,...kv}. Best-effort: never fails, never blocks the caller.
# project = main checkout of the repo (also from inside a worker worktree); a project=<path> pair overrides it. Values cut to 500 chars
# so a line stays under PIPE_BUF and `>>` appends are atomic between concurrent scripts.
f="${CLOZ_EVENTS:-${CLOZ_HOME:-$HOME/.local/state/cloz}/events.jsonl}"
type=${1:-}; [ -n "$type" ] || exit 0; shift
# CLOZ_ONCE (set by cloz-finish, per report version): a send already noted under that key is not repeated. A kill between the send
# and the note still repeats it (measured in tests/finish-graph-sends.test.sh).
once=${CLOZ_ONCE:+$CLOZ_ONCE.$(printf '%s\0' emit "$type" "$@" | cksum | tr ' ' -)}
[ -n "$once" ] && [ -e "$once" ] && exit 0
gc=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) && proj=$(dirname "$gc") || proj=$PWD
mkdir -p "$(dirname "$f")" 2>/dev/null
jq -cn --arg type "$type" --arg proj "$proj" --argjson ts "$(date +%s)" '
  [$ARGS.positional[] | capture("^(?<k>[a-z_0-9]+)=(?<v>.*)$"; "s") | {(.k): .v[:500]}] | add // {}
  | {project:$proj} + . + {ts:$ts, type:$type}' --args "$@" 2>/dev/null >> "$f" && [ -n "$once" ] && : > "$once"
exit 0
