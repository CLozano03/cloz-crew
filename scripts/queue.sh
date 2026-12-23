#!/usr/bin/env bash
# queue.sh add <root> <role> <skill> <id> <ticket> <reason> | list | drain [--auto]
# Spawns that cloz-spawn could not launch (budget or quota) wait here, oldest first. A drain launches as many as the gates
# now allow, in order, and stops at the first block. `drain` (= `cloz-spawn --drain`) covers every project; `drain --auto`
# (run by an open orchestrator's crew-inbox) only what that orchestrator queued, in any repo (entry .dir = its state dir;
# entries without one: the current repo), and prints at most one line. Nothing drains with no orchestrator open.
# Older than 24 h, or a spawn failing for another reason: the entry stays and files ONE decision, carried out by a later drain.
set -euo pipefail
Q="${CLOZ_HOME:-$HOME/.local/state/cloz}/queue"; mkdir -p "$Q"
here=$(dirname "$(readlink -f "$0")")
case "${1:-list}" in
  add) shift; root=$1 role=$2 skill=$3 id=$4 ticket=$(readlink -f "$5") reason=$6
    for f in "$Q"/*.json; do [ -f "$f" ] && [ "$(jq -r .id "$f")" = "$id" ] && [ "$(jq -r .root "$f")" = "$root" ] && { echo "already queued: $id"; exit 0; }; done
    dir=$(. "$here/lib.sh"; printf %s "$CLOZ_DIR") # the queuer's state dir: its orchestrator launches it and gets the report
    jq -cn --arg dir "$dir" --arg root "$root" --arg role "$role" --arg skill "$skill" --arg id "$id" --arg ticket "$ticket" --arg reason "$reason" \
      --arg any "${CLOZ_ANY_TICKET:-0}" --argjson t "$(date +%s)" '{t:$t,dir:$dir,root:$root,role:$role,skill:$skill,id:$id,ticket:$ticket,reason:$reason,any:$any}' > "$Q/.$id.tmp"
    mv "$Q/.$id.tmp" "$Q/$(date +%s)-$id.json" # atomic: a drain never reads half an entry
    "$here/emit.sh" worker.queued project="$root" id="$id" profile="$role" skill="$skill" reason="$reason"
    echo "QUEUED $id ($reason). An open orchestrator launches it when the gates allow; or: cloz-spawn --drain" ;;
  list) shopt -s nullglob; fs=("$Q"/*.json); [ ${#fs[@]} = 0 ] && { echo "queue empty"; exit 0; }
    for f in "${fs[@]}"; do jq -r '"\(.id)\t\(.role)\t\(.skill)\t\(.root|split("/")|last)\t\(.reason)"' "$f"; done | column -t -s $'\t' ;;
  drain) auto=0; [ "${2:-}" != --auto ] || { auto=1; mine=$(git rev-parse --show-toplevel); mydir=$(. "$here/lib.sh"; printf %s "$CLOZ_DIR"); }
    exec 9>"$Q/.lock"; flock 9 # one drain at a time: an entry is launched once
    shopt -s nullglob; n=0; launched=(); filed=(); old=(); gone=()
    say() { [ $auto = 1 ] || echo "$@"; }
    edit() { jq -c "$@" "$f" > "$f.tmp" && mv "$f.tmp" "$f"; }
    # ask <key> <title> <yes-option>: file one decision for entry $f and remember it under <key>
    ask() { local d; d=$("$here/decide.sh" new --from queue --worker none --urgency now --project "$project" --title "$2" \
        --ctx "$(jq -r '"\(.role)/\(.skill) in \(.root), queued \(.t|strflocaltime("%F %H:%M")). Ticket: \(.ticket)"' "$f")" \
        --opt "$3" --opt "remove: delete it from the queue" 2>/dev/null 9>&- | tail -1) || return 0
      edit --arg k "$1" --arg d "$d" '.[$k]=$d'; filed+=("$id"); }
    for f in "$Q"/*.json; do
      [ $auto = 0 ] || kill -0 "$PPID" 2>/dev/null || break # the orchestrator closed while we were launching
      [ -f "$f" ] || continue
      id=$(jq -r .id "$f"); root=$(jq -r .root "$f")
      dir=$(jq -r '.dir // empty' "$f")
      if [ $auto = 1 ]; then if [ -n "$dir" ]; then [ "$dir" = "$mydir" ]; else [ "$root" = "$mine" ]; fi || continue; fi
      project=$(basename "$root"); [ -z "$dir" ] || { project=${dir##*/}; project=${project%-*}; } # where its human looks
      [ -f "$(jq -r .ticket "$f")" ] || { say "drop $id: ticket file is gone"; rm -f "$f"; gone+=("$id"); continue; }
      for k in age fail; do # carry out an answered decision
        opt="launch: start it now"; [ $k = age ] || opt="retry: try to launch it again"
        d=$(jq -r ".${k}_dec // empty" "$f"); a="$Q/../decisions/done/$d.md"
        [ -n "$d" ] && [ -f "$a" ] || continue
        ans=$(sed -n 's/^answer: *//p' "$a" | tail -1)
        case ${ans,,} in
          remove*) t=$(jq -r .ticket "$f") # a removed review must not leave its ticket "in review" in silence
            case "$id $t" in *-review\ */briefs/*-review.md) if [ -f "${t%/briefs/*}/review/${id%-review}" ]; then
              why=$(cd "$root" && CLOZ_ORCH_DIR=${t%/briefs/*} "$here/finish.sh" --nolaunch "$id" "its queued review was removed (decision $d)" 2>&1 9>&-) || { say "$why"; break; }
              filed+=("$id"); fi ;;
              *) if [ -n "$dir" ] && [ -f "$dir/fixof/$id" ]; then # a removed automatic fix must not leave its ticket held in silence
                why=$(cd "$root" && CLOZ_ORCH_DIR=$dir "$here/finish.sh" --nofix "$id" "Its queued fix $id was removed (decision $d)" 2>&1 9>&-) || { say "$why"; break; }
                filed+=("$id"); fi ;; esac
            say "removed $id (decision $d)"; rm -f "$f"; break ;;
          launch*|retry*) edit --arg k "$k" 'del(.[$k+"_dec"]) | if $k=="age" then .age_ok=true else . end' ;;
          ?*) ask ${k}_dec "Queued $id: answer \"$(cut -c1-60 <<<"$ans")\" is not an option. Which one?" "$opt" ;;
        esac
      done
      [ -f "$f" ] || continue
      if [ "$(jq -r .age_ok "$f")" != true ] && [ $(($(date +%s) - $(jq -r .t "$f"))) -gt 86400 ]; then
        [ -n "$(jq -r '.age_dec // empty' "$f")" ] || ask age_dec "Queued $id is older than 24 h: launch or remove?" "launch: start it now"
        old+=("$id"); continue; fi
      failed=$(jq -r '.fail_dec // empty' "$f")
      [ $auto = 0 ] || [ -z "$failed" ] || continue # waits for its answer: no retry loop
      any=$(jq -r '.any // empty' "$f"); t=$(jq -r .ticket "$f"); review=0
      case "$id $t" in *-review\ */briefs/*-review.md) review=1 any=1;; esac # finish.sh's review brief is not a .scratch ticket
      # finish.sh launches and drops queued reviews under its task lock: hold it, so a review is never launched twice
      if [ $review = 1 ]; then k=${id%-review}; mkdir -p "${t%/briefs/*}/locks"; exec 8>"${t%/briefs/*}/locks/$k"; flock 8; [ -f "$f" ] || { exec 8>&-; continue; }; fi
      set +e; out=$(cd "$root" && { [ -z "$dir" ] || export CLOZ_ORCH_DIR="$dir"; } && CLOZ_NO_QUEUE=1 CLOZ_ANY_TICKET=${any:-${CLOZ_ANY_TICKET:-0}} "${CLOZ_SPAWN_CMD:-$here/spawn.sh}" \
        "$(jq -r .role "$f")" "$(jq -r .skill "$f")" "$id" "$(jq -r .ticket "$f")" 2>&1 8>&- 9>&-); rc=$?; set -e
      case $rc in
        0) rm -f "$f"; n=$((n+1)); launched+=("$id"); say "launched $id" ;;
        3|5) say "stop: still blocked ($(echo "$out" | tail -1))"; break ;;
        *) say "failed $id (kept in queue): $(echo "$out" | tail -1)"
          # a review nobody launches would hold its work in silence: finish.sh asks the human, and it leaves the queue once asked
          if [ $review = 1 ]; then
            if why=$(cd "$root" && CLOZ_FINISH_LOCK=$k CLOZ_ORCH_DIR=${t%/briefs/*} "$here/finish.sh" --nolaunch "$id" $rc 2>&1 8>&- 9>&-); then
              rm -f "$f"; filed+=("$id"); say "decision filed for $id, removed from the queue (cloz-decide list)"
            else say "$why"; fi
          else [ -n "$failed" ] || ask fail_dec "Queued $id failed to launch: $(echo "$out" | tail -1 | cut -c1-150)" "retry: try to launch it again"; fi ;;
      esac
      exec 8>&-
    done
    list() { local IFS=,; local s="$*"; echo "${s//,/, }"; }
    if [ $auto = 0 ]; then
      [ ${#old[@]} = 0 ] || echo "skipped (older than 24 h, see cloz-decide list): $(list "${old[@]}")"
      echo "drained $n"
    else
      line=""
      [ ${#launched[@]} = 0 ] || line="launched $(list "${launched[@]}")"
      [ ${#filed[@]} = 0 ] || line="${line:+$line; }decision filed for $(list "${filed[@]}") (cloz-decide list)"
      [ ${#gone[@]} = 0 ] || line="${line:+$line; }dropped $(list "${gone[@]}") (ticket file is gone)"
      [ -z "$line" ] || echo "Queue: $line"
    fi ;;
  *) echo "usage: cloz-queue add|list|drain [--auto]" >&2; exit 2 ;;
esac
