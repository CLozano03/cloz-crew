#!/usr/bin/env bash
# finish.sh <task-id> -> post-report handling for one worker whose inbox report exists: prints the report, mirrors it to
# Jira, records usage, closes the pane. Shared by cloz-await (blocking) and the clozpi crew-inbox extension (push).
# Idempotent per report version: a second call for an unchanged report prints nothing (mtime marker in $CLOZ_DIR/done).
set -euo pipefail
. "$(dirname "$(readlink -f "$0")")/lib.sh"
here=$(dirname "$(readlink -f "$0")")
trap '' PIPE
# One finish.sh per task at a time (a worker and its review share review/<id>). -o: what we spawn does not inherit the lock.
case ${1:-} in --dead|--nolaunch) key=${2%-review} ;; *) key=${1%-review} ;; esac
if [ "${CLOZ_FINISH_LOCK:-}" != "$key" ]; then mkdir -p "$CLOZ_DIR/locks"
  CLOZ_FINISH_LOCK=$key exec flock -o "$CLOZ_DIR/locks/$key" "$here/finish.sh" "$@"; fi
unset CLOZ_FINISH_LOCK
# Review before merge: $CLOZ_DIR/review/<id> = a DONE not merged yet. Line 1 = the reviewed commit, line 2 (only when the
# review cannot approve it) = dead|nolaunch|rejected|conflict|held. held = the worker's last report was not a passing DONE: no
# older review merges, commits or re-reviews the work; only a new passing DONE (or the human) lifts it. wt.sh merge removes it; cloz-status reads it.
say() { echo "$*" 2>/dev/null || true; } # a reader that stopped early (grep -q) must not abort the bookkeeping
decision() { # review-id title context. Returns 1, and says why, when it could not be filed.
  local err; err=$("$here/decide.sh" new --from "$1" --title "$2" --ctx "$3" --opt "fix: respawn a worker on the findings" \
    --opt "accept: ship as is" --opt "drop: abandon the ticket" --rec fix 2>&1 >/dev/null) ||
    { say "ERROR: the decision \"$2\" could not be filed: $(echo "$err" | tail -1)"; return 1; }; }
unmerged() { echo "Not merged (accept = cloz-wt merge $1, then cloz-wt drop $1)"; } # id
held() { [ "$(sed -n 2p "$CLOZ_DIR/review/$1" 2>/dev/null)" = held ]; } # id
mark() { held "$1" || sed -i "1!d; 1a $2" "$CLOZ_DIR/review/$1"; } # id outcome
reviewing() { sed -n 's/^Commit: //p' "$CLOZ_DIR/briefs/$1-review.md" 2>/dev/null | tail -1; } # id -> the commit its review was briefed with
nolaunch() { # id spawn-exit: no review will run, so a human decides
  local m=""; [ ! -f "$CLOZ_DIR/review/$1" ] || { mark "$1" nolaunch; m="$(unmerged "$1"). "; }
  decision "$1-review" "Review of $1 could not be launched" "Review report: $CLOZ_DIR/inbox/$1-review.md. ${m}cloz-spawn exit $2"; }
# Auto review (roadmap #8): one review worker per report version of a DONE that passed both gates (or per new commit of work in
# review). Quota/queue/budget apply.
launch_review() { # id
  local review=$1 tk rep b rc=0
  # One review at a time: its brief records what it reviews, so it is not rewritten under it. Its verdict starts the next one.
  if [ -f "$CLOZ_DIR/review/$review" ] && [ -f "$CLOZ_DIR/panes/$review-review" ]; then
    say "NOT MERGED: a review of $review is still running; the new commit gets its own review after it."; return 0; fi
  tk=$(ls "$oroot"/.scratch/*/issues/"$review".md 2>/dev/null | head -1 || true); rep=$CLOZ_DIR/inbox/$review.md
  mkdir -p "$CLOZ_DIR/briefs"; b="$CLOZ_DIR/briefs/$review-review.md"
  { echo "Review the work of task $review. Do not fix anything; report findings."
    echo "Ticket (spec is its sibling spec.md): ${tk:-not found for $review; ask via the report}"
    echo "Worker report: $rep"; grep -E '^(COMMIT|EVIDENCE):' "$rep" | head -3 || true
    if [ -f "$CLOZ_DIR/review/$review" ]; then (. "$CLOZ_DIR/wt/$review.env"
      echo "Branch: $branch"; echo "Worktree: $path"; echo "Commit: $(head -1 "$CLOZ_DIR/review/$review")"
      echo "Review that exact commit (git -C $path diff $base $(head -1 "$CLOZ_DIR/review/$review")) against the ticket. STATUS: DONE if OK, FAIL with findings otherwise.")
    else echo "Review the commit/diff named above against the ticket. STATUS: DONE if OK, FAIL with findings otherwise."; fi; } > "$b"
  # Unmerged work: an earlier review's report must not speak for this commit (a queued launch would leave it in place).
  if [ -f "$CLOZ_DIR/review/$review" ] && [ -e "$CLOZ_DIR/inbox/$review-review.md" ]; then
    mkdir -p "$CLOZ_DIR/archive"; mv "$CLOZ_DIR/inbox/$review-review.md" "$CLOZ_DIR/archive/$review-review.$(date +%s%N).md"; rm -f "$CLOZ_DIR/done/$review-review"; fi
  # The brief lives outside the repo so it cannot be a .scratch ticket: documented escape CLOZ_ANY_TICKET=1 (ticket-check.sh), this call only.
  CLOZ_ANY_TICKET=1 "${CLOZ_SPAWN_CMD:-$here/spawn.sh}" review code-review "$review-review" "$b" >/dev/null 2>&1 || rc=$?
  if [ $rc = 0 ]; then local q; for q in "${CLOZ_HOME:-$HOME/.local/state/cloz}"/queue/*-"$review-review".json; do # launched now: a queued copy would run it twice
    [ ! -f "$q" ] || [ "$(jq -r .ticket "$q")" != "$(readlink -f "$b")" ] || rm -f "$q"; done; fi
  if [ $rc != 0 ] && [ $rc != 4 ] && [ -f "$CLOZ_DIR/review/$review" ]; then # 4 = queued: it just waits
    if nolaunch "$review" $rc; then say "NOT MERGED: the review of $review could not be launched; decision filed (cloz-decide list)."
    else say "NOT MERGED: the review of $review could not be launched."; fi; fi; }
# finish.sh --nolaunch <review-id> <spawn-exit>: queue.sh could not launch a queued review. Exit 1 = no decision filed.
if [ "${1:-}" = --nolaunch ]; then nolaunch "${2%-review}" "$3"; exit; fi
# finish.sh --dead <id>: the worker vanished with no report: close its pane and print the NOTIFY HUMAN payload.
#   Verified here (worker_gone in lib.sh), not by the caller: a live or just-started worker is never declared dead.
if [ "${1:-}" = --dead ]; then id=$2
  case $id in *.ready) rm -f "$CLOZ_DIR/panes/$id"; exit 0;; esac # old spawn.sh ready signal left in panes/: not a worker
  worker_gone "$id" || exit 0 # still alive or still starting: say nothing, close nothing (callers may be stale)
  close_worker_pane "$id"
  "$here/emit.sh" worker.dead id="$id"
  o=${id%-review}
  if [ "$o" != "$id" ] && [ -f "$CLOZ_DIR/review/$o" ]; then mark "$o" dead
    if ! held "$o" && [ "$(reviewing "$o")" != "$(head -1 "$CLOZ_DIR/review/$o")" ]; then # it was reviewing an old commit
      echo "$id: agent gone, no report; reviewing the newer commit of $o"
      sed -i '1!d' "$CLOZ_DIR/review/$o"; oroot=$(cat "$CLOZ_DIR/roots/$o" 2>/dev/null || echo "$root"); launch_review "$o"
    elif decision "$id" "Review of $o died without a report" "Review report: $CLOZ_DIR/inbox/$id.md. $(unmerged "$o")"; then
      echo "$id: agent gone, no report; $o is not merged, decision filed (cloz-decide list)"; fi
    exit 0; fi
  echo "$id: agent gone, no report"; notify_human "Worker $id died without a report" "No inbox report and no agent." "retry: cloz-spawn it again" "direct: do the ticket directly" "drop: abandon this ticket"; exit 0; fi
# A failed auto-review gets ONE automatic fix per original ticket (CLOZ_AUTO_FIX=0 disables). Returns 1 = ask the human.
note=""
auto_fix() { # original-id review-report
  local orig=$1 rep=$2 tk prof skill claim sum old dir nn fid fix rc=0 oroot had_wt=1
  [ "${CLOZ_AUTO_FIX:-1}" != 0 ] || return 1
  tk=$(cat "$CLOZ_DIR/tickets/$orig" 2>/dev/null || true)
  [[ $tk == */issues/$orig.md && -f $tk ]] || tk=$(ls "$root"/.scratch/*/issues/"$orig".md 2>/dev/null | head -1 || true)
  [ -n "$tk" ] && ! grep -q '^Fix-of:' "$tk" || return 1 # a fix of a fix is never launched
  prof=$(jq -r '.profile // empty' "$CLOZ_DIR/meta/$orig.json" 2>/dev/null || true)
  skill=$(jq -r '.skill // empty' "$CLOZ_DIR/meta/$orig.json" 2>/dev/null || true)
  [ -n "$prof" ] && [ -n "$skill" ] || return 1
  # One claim per ticket PATH: line 1 = report checksum + fix id (written BEFORE launching), line 2 = outcome (after).
  # The lock makes a concurrent run wait; the kernel drops it on a kill, leaving a claim with no outcome -> ask.
  mkdir -p "$CLOZ_DIR/fixes"; flock 9 # fd 9 = caller's redirect, so the lock ends with the call
  claim=$CLOZ_DIR/fixes/$orig-$(printf %s "$tk" | cksum | cut -d' ' -f1); sum=$(cksum < "$rep" | tr ' ' -)
  if [ -f "$claim" ]; then
    read -r old fid < "$claim" || true
    if [ "$(sed -n 2p "$claim")" = "" ]; then note="Automatic fix $fid may already be launched (launch interrupted): check it before respawning."; return 1; fi
    [ "$old" = "$sum" ] || return 1
    echo "AUTO FIX: $fid already launched or queued for this report; do not start your own fix."; return 0; fi
  dir=$(dirname "$tk")
  nn=$(ls "$dir" | sed -n 's/^\([0-9]*\).*\.md$/\1/p' | sort -n | tail -1)
  # worker state is keyed by bare id: skip numbers whose fix id another feature already uses
  while nn=$((10#$nn + 1)); fid=$(printf '%02d' "$nn")-fix-${orig#*-}; compgen -G "${dir%/*/issues}/*/issues/$fid.md" >/dev/null; do :; done
  fix=$dir/$fid.md; echo "$sum $fid" > "$claim"
  { echo "# ${fid%%-*}: Fix the review findings of $orig"; echo
    echo "Fix-of: $tk"; echo "Review report: $rep"; grep '^Scope:' "$tk" || true
    echo "**Blocked by:** None (can start immediately)"; echo
    echo "- [ ] Every finding in the review report is fixed, and the original ticket's criteria still hold."; } > "$fix"
  CLOZ_ANY_TICKET=0 "$here/ticket-check.sh" "$fix" >/dev/null 2>&1 || { rm -f "$fix" "$claim"; return 1; }
  oroot=$(cat "$CLOZ_DIR/roots/$orig" 2>/dev/null || echo "$root") # cross-project: spawn in the original's repo, state stays here
  [ -f "$CLOZ_DIR/wt/$fid.env" ] || had_wt=0
  (cd "$oroot" && CLOZ_ORCH_DIR=$CLOZ_DIR "${CLOZ_SPAWN_CMD:-$here/spawn.sh}" "$prof" "$skill" "$fid" "$fix") >/dev/null 2>&1 9>&- || rc=$?
  case $rc in
    0) echo launched >> "$claim"; echo "AUTO FIX: launched $fid ($prof) for the failed review of $orig; do not start your own fix." ;;
    4) echo queued >> "$claim"; echo "AUTO FIX: queued $fid ($prof) for the failed review of $orig (it launches from the queue by itself); do not start your own fix." ;;
    *) if [ $rc -gt 128 ]; then note="Automatic fix $fid may already be launched (spawn killed): check it before respawning."; return 1; fi
      # refused: leave nothing behind that blocks a later fix (the worktree only if this spawn made it)
      [ "$had_wt" = 1 ] || [ ! -f "$CLOZ_DIR/wt/$fid.env" ] || (cd "$oroot" && CLOZ_ORCH_DIR=$CLOZ_DIR "$here/wt.sh" drop "$fid") >/dev/null 2>&1 || true
      rm -f "$fix" "$claim"; return 1 ;;
  esac; }
id=$1; f="$CLOZ_DIR/inbox/$id.md"
[ -s "$f" ] || { echo "$id: no report" >&2; exit 1; }
mkdir -p "$CLOZ_DIR/done"; ver=$(stat -c %Y "$f"); [ "$(cat "$CLOZ_DIR/done/$id" 2>/dev/null)" = "$ver" ] && exit 0
cat "$f"; [ -z "$(tail -c1 "$f")" ] || echo # whatever follows starts on its own line
st=$(sed -n 's/^STATUS: *\([A-Z]*\).*/\1/p' "$f" | head -1)
# Report gate: STATUS must be DONE|FAIL|BLOCKED; DONE needs an evidence line (EVIDENCE:/CHECKS:/COMMIT: with content). Else BLOCKED by policy.
why=""
case $st in
  DONE) grep -qE '^(EVIDENCE|CHECKS|COMMIT):[[:space:]]*[^[:space:]]' "$f" || why="DONE without evidence (EVIDENCE:/CHECKS:/COMMIT: line)" ;;
  FAIL|BLOCKED) ;;
  *) why="missing or invalid STATUS line (DONE|FAIL|BLOCKED)" ;;
esac
# Policy gate (rules/*.rule via policy-check.sh): a blocking hit on a DONE report also blocks it (nothing deleted); "warn: " lines are only printed.
if [ -z "$why" ] && [ "$st" = DONE ]; then pc=0; hits=$("$here/policy-check.sh" "$id" 2>&1) || pc=$?
  if [ $pc = 0 ]; then echo "$hits" | grep '^warn: ' || true
  else why="policy violation: $(echo "$hits" | grep -v '^warn: ' | tr '\n' ';' | cut -c1-300)"; echo "$hits"; fi; fi
# Profile's AUTO_REVIEW (unknown/missing profile = 1); CLOZ_AUTO_REVIEW=0 disables. Never for a review itself (-review id loop guard).
prof=$(jq -r '.profile // empty' "$CLOZ_DIR/meta/$id.json" 2>/dev/null || true)
ar=$(eval "$("$here/profiles.sh" resolve "${prof:-_}" 2>/dev/null)"; echo "${p_auto_review:-1}") # subshell: leaves our variables alone
orig=${id%-review}; wants_review=0; review=""
[ "${CLOZ_AUTO_REVIEW:-1}" = 0 ] || [ "$ar" = 0 ] || [ "$orig" != "$id" ] || wants_review=1
oroot=$(cat "$CLOZ_DIR/roots/$orig" 2>/dev/null || echo "$root") # cross-project: git work happens in the worker's repo
wt() { (cd "$oroot" && CLOZ_ORCH_DIR=$CLOZ_DIR "$here/wt.sh" "$@"); }
# Worktree (wt.sh): a clean DONE that gets a review stays on its branch until that review says DONE; without one it is merged now.
if [ -z "$why" ] && [ "$st" = DONE ] && [ -f "$CLOZ_DIR/wt/$id.env" ]; then
  if [ $wants_review = 1 ]; then
    if sha=$(wt commit "$id" 2>&1 | tail -1); then mkdir -p "$CLOZ_DIR/review"; echo "$sha" > "$CLOZ_DIR/review/$id"; review=$id
      say "IN REVIEW: $id is not merged until its review says DONE; do not start its dependents."
    else why=$sha; fi
  else mc=0; mo=$(wt merge "$id" 2>&1) || mc=$?
    if [ $mc = 0 ]; then wt drop "$id" >/dev/null 2>&1 || true; else why=$(echo "$mo" | tail -1); fi; fi
elif [ $wants_review = 1 ] && [ -z "$why" ] && [ "$st" = DONE ]; then review=$id; fi
# The worker's latest word: anything but a passing DONE holds work that is in review.
[ "$orig" != "$id" ] || [ ! -f "$CLOZ_DIR/review/$id" ] || { [ "$st" = DONE ] && [ -z "$why" ]; } || mark "$id" held
# A review speaks only for the commit it was briefed with: a newer DONE (or, on approval, a moved branch) is reviewed again and
# the old verdict is dropped. Approval merges that commit, not the branch.
stale=0
if [ "$orig" != "$id" ] && [ -f "$CLOZ_DIR/review/$orig" ] && [ -f "$CLOZ_DIR/wt/$orig.env" ]; then
  if held "$orig"; then say "NOT MERGED: the last report of $orig is not a passing DONE; its next one gets a new review."; else
  sha=$(reviewing "$orig"); now=$(head -1 "$CLOZ_DIR/review/$orig"); ok=0; mc=0
  [ -n "$why" ] || [ "$st" != DONE ] || ok=1
  if [ $ok = 1 ] && [ -f "$CLOZ_DIR/panes/$orig" ]; then ok=0; say "NOT MERGED: worker $orig is running again; its next DONE gets a new review."
  elif [ $ok = 1 ]; then tip=$(wt commit "$orig" 2>&1 | tail -1) && now=$tip || true; fi
  if [ ! -f "$CLOZ_DIR/panes/$orig" ] && [ "$now" != "$sha" ]; then stale=1; echo "$now" > "$CLOZ_DIR/review/$orig"; review=$orig
    say "NOT MERGED: $orig moved after the review started; reviewing $now."
  elif [ $ok = 1 ]; then mo=$(wt merge "$orig" "$sha" 2>&1) || mc=$?
    if [ $mc = 0 ]; then say "MERGED: $orig (review DONE)."
      if ! wt drop "$orig" >/dev/null 2>&1; then tip=$(wt commit "$orig" 2>&1 | tail -1) || tip=$sha
        if [ "$tip" != "$sha" ]; then echo "$tip" > "$CLOZ_DIR/review/$orig"; review=$orig # landed during the merge
          say "NOT MERGED: $tip landed on $orig during the merge; reviewing it."; fi; fi
    else mark "$orig" conflict; mo=$(echo "$mo" | tail -1); say "STATUS: BLOCKED (policy: $mo)"
      notify_human "Worker $orig approved but not merged" "$mo" "retry: respawn with the fix" "direct: do it directly" "drop: abandon"
      "$here/jira.sh" comment "$orig" "cloz: worker BLOCKED (policy: $mo)" >/dev/null 2>&1 || true; fi; fi fi
fi
if [ -n "$why" ]; then st=BLOCKED; echo "STATUS: BLOCKED (policy: $why)"
  [ "$orig" != "$id" ] && [ -f "$CLOZ_DIR/review/$orig" ] || # a rejected review of unmerged work files a decision below instead
  notify_human "Worker $id report blocked by policy" "$why" "retry: respawn with the fix" "direct: do it directly" "drop: abandon"; fi
# Jira mirror (no-op unless CLOZ_JIRA_PROJECT): DONE -> review, FAIL/BLOCKED -> one-line comment. Humans close.
case $st in
  DONE) "$here/jira.sh" move "$id" review "cloz: worker DONE" >/dev/null 2>&1 || true
    [ "${id%-review}" = "$id" ] || [ $stale = 1 ] || "$here/progress.sh" "${id%-review}" SIGO "review OK" >/dev/null 2>&1 || true ;; # a review's own DONE: one log line, nothing for the human
  FAIL|BLOCKED) if [ $stale = 1 ]; then :
    elif [ "$orig" != "$id" ] && [ -f "$CLOZ_DIR/review/$orig" ]; then # unmerged work: always ask, no automatic fix (yet)
      [ -z "$why" ] || mark "$orig" rejected
      decision "$id" "Review of $orig reported $st" "Review report: $f. $(unmerged "$orig")${why:+. $why}" || true
    elif [ -n "$why" ]; then :
    elif [ "${id%-review}" != "$id" ]; then # an auto-review found problems: auto-fix on FAIL, else one decision for the human, with the review report path
      [ "$st" = FAIL ] && auto_fix "${id%-review}" "$f" 9>>"$CLOZ_DIR/fix.lock" ||
      decision "$id" "Review of ${id%-review} reported $st" "Review report: $f${note:+. $note}" || true
    else notify_human "Worker $id reported $st" "See the report above." "retry: respawn with the fix" "direct: do it directly" "drop: abandon"; fi
    "$here/jira.sh" comment "$id" "cloz: worker $([ -n "$why" ] && echo "BLOCKED (policy: $why)" || sed -n 's/^STATUS: *//p' "$f" | head -1), see inbox report" >/dev/null 2>&1 || true ;;
esac
"$here/usage-log.sh" record "$id" 2>/dev/null || true # usage dataset (best effort)
case $st in DONE) ev=completed;; FAIL) ev=failed;; *) ev=blocked;; esac
"$here/emit.sh" worker.$ev id="$id" status="$st" reason="$why" report="$f" # dashboard event log: once per report version
close_worker_pane "$id"
echo "$ver" > "$CLOZ_DIR/done/$id"
# Launched last: a re-review reuses this report's id, so its pane must already be closed.
if [ -n "$review" ]; then launch_review "$review"; fi # not `||`: that would switch errexit off inside
