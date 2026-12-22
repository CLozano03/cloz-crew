#!/usr/bin/env bash
# serve.sh <name> <command> | list | stop <name> -> long-lived servers, each in its own herdr pane (tab "servers"), so they
# survive a session change. Records live in $CLOZ_DIR/servers/<name> (line 1 pane, line 2 command), apart from worker records.
set -euo pipefail
here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
. "$here/scripts/lib.sh"
usage() { echo "usage: cloz-serve <name> <command> | list | stop <name>" >&2; exit 2; }
[ "${HERDR_ENV:-}" = 1 ] || { echo "not inside herdr" >&2; exit 1; }
dir=$CLOZ_DIR/servers
alive() { herdr pane get "$1" >/dev/null 2>&1; }
# running = something other than the pane's shell is in the foreground; unknown = herdr could not tell (never type then)
state_of() {
  local s
  s=$(herdr pane process-info --pane "$1" 2>/dev/null | jq -r '.result.process_info | select(.shell_pid and .foreground_process_group_id)
    | if .foreground_process_group_id != .shell_pid then "running" else "stopped" end' 2>/dev/null) || s=
  echo "${s:-unknown}"
}

case ${1:-} in
  "") usage ;;
  list)
    for f in "$dir"/*; do
      [ -f "$f" ] || continue
      { read -r pane; read -r cmd; } < "$f"
      state=gone; if alive "$pane"; then state=$(state_of "$pane"); fi
      printf '%-16s %-8s %-8s %s\n' "${f##*/}" "$pane" "$state" "$cmd"
    done ;;
  stop)
    name=${2:-}; [ -n "$name" ] || usage
    [[ $name != */* ]] && [ -f "$dir/$name" ] || { echo "no server named '$name' (see cloz-serve list)" >&2; exit 1; }
    read -r pane < "$dir/$name"
    if alive "$pane"; then herdr pane close "$pane" >/dev/null; fi
    rm -f "$dir/$name"; echo "stopped $name" ;;
  *)
    name=$1; shift; [ $# -ge 1 ] || usage
    [[ $name =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { echo "bad server name '$name' (letters, digits, . _ -)" >&2; exit 2; }
    # one argument is a shell line; several keep their word boundaries
    if [ $# = 1 ]; then cmd=$1; else cmd=$(printf '%q ' "$@"); cmd=${cmd% }; fi
    [[ $cmd != *$'\n'* ]] || { echo "command must be one line" >&2; exit 2; }
    pane=""; [ ! -f "$dir/$name" ] || read -r pane < "$dir/$name"
    if [ -n "$pane" ] && alive "$pane"; then
      state=$(state_of "$pane")
      if [ "$state" = running ]; then
        herdr pane send-keys "$pane" ctrl+c >/dev/null
        n=${CLOZ_SERVE_STOP_TRIES:-50}
        while state=$(state_of "$pane"); [ "$state" != stopped ]; do
          n=$((n-1)); [ $n -gt 0 ] || break
          sleep 0.1
        done
      fi
      case $state in
        running) echo "server '$name' did not stop on ctrl+c (pane $pane): cloz-serve stop $name, then start it again" >&2; exit 1 ;;
        unknown) echo "cannot read the state of pane $pane: nothing typed; retry, or cloz-serve stop $name and start it again" >&2; exit 1 ;;
      esac
    else
      pane=$(CLOZ_TAB=servers "$here/scripts/place.sh" "$PWD" servers "${CLOZ_WORKSPACE:-}")
      [ -n "$pane" ] || { echo "could not open a pane for '$name'" >&2; exit 1; }
    fi
    mkdir -p "$dir"; printf '%s\n%s\n' "$pane" "$cmd" > "$dir/$name" # recorded first: a failed run can still be stopped
    # bash -c: the command gets its own process group (so `running` sees it) whatever it is made of
    herdr pane run "$pane" "cd $(printf %q "$PWD") && bash -c $(printf %q "$cmd")" >/dev/null
    echo "$name $pane" ;;
esac
