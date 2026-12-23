#!/usr/bin/env bash
# queue.sh add <root> <role> <skill> <id> <ticket> <reason> | list | drain
# Spawns that cloz-spawn could not launch (budget or quota) wait here, oldest first. Nothing runs by itself:
# `cloz-spawn --drain` (or the orchestrator) launches as many as the gates now allow, in order, and stops at the first block.
set -euo pipefail
Q="${CLOZ_HOME:-$HOME/.local/state/cloz}/queue"; mkdir -p "$Q"
here=$(dirname "$(readlink -f "$0")")
case "${1:-list}" in
  add) shift; root=$1 role=$2 skill=$3 id=$4 ticket=$(readlink -f "$5") reason=$6
    for f in "$Q"/*.json; do [ -f "$f" ] && [ "$(jq -r .id "$f")" = "$id" ] && [ "$(jq -r .root "$f")" = "$root" ] && { echo "already queued: $id"; exit 0; }; done
    jq -cn --arg root "$root" --arg role "$role" --arg skill "$skill" --arg id "$id" --arg ticket "$ticket" --arg reason "$reason" \
      --argjson t "$(date +%s)" '{t:$t,root:$root,role:$role,skill:$skill,id:$id,ticket:$ticket,reason:$reason}' > "$Q/$(date +%s)-$id.json"
    "$here/emit.sh" worker.queued project="$root" id="$id" profile="$role" skill="$skill" reason="$reason"
    echo "QUEUED $id ($reason). Launch later with: cloz-spawn --drain" ;;
  list) shopt -s nullglob; fs=("$Q"/*.json); [ ${#fs[@]} = 0 ] && { echo "queue empty"; exit 0; }
    for f in "${fs[@]}"; do jq -r '"\(.id)\t\(.role)\t\(.skill)\t\(.root|split("/")|last)\t\(.reason)"' "$f"; done | column -t -s $'\t' ;;
  drain) shopt -s nullglob; n=0
    for f in "$Q"/*.json; do
      id=$(jq -r .id "$f"); root=$(jq -r .root "$f")
      [ -f "$(jq -r .ticket "$f")" ] || { echo "drop $id: ticket file is gone"; rm -f "$f"; continue; }
      any=0; case "$id $(jq -r .ticket "$f")" in *-review\ */briefs/*-review.md) any=1;; esac # finish.sh's review brief is not a .scratch ticket
      set +e; out=$(cd "$root" && CLOZ_ANY_TICKET=$any CLOZ_NO_QUEUE=1 "$here/spawn.sh" "$(jq -r .role "$f")" "$(jq -r .skill "$f")" "$id" "$(jq -r .ticket "$f")" 2>&1); rc=$?; set -e
      case $rc in
        0) rm -f "$f"; n=$((n+1)); echo "launched $id" ;;
        3|5) echo "stop: still blocked ($(echo "$out" | tail -1))"; break ;;
        *) echo "failed $id (kept in queue): $(echo "$out" | tail -1)"
          # a review nobody launches would hold its work in silence: ask the human, and leave the queue once asked
          if [ $any = 1 ]; then t=$(jq -r .ticket "$f"); (cd "$root" && CLOZ_ORCH_DIR=${t%/briefs/*} "$here/finish.sh" --nolaunch "$id" $rc) && rm -f "$f" &&
            echo "decision filed for $id, removed from the queue (cloz-decide list)" || true; fi ;;
      esac
    done; echo "drained $n" ;;
  *) echo "usage: cloz-queue add|list|drain" >&2; exit 2 ;;
esac
