#!/usr/bin/env bash
# finish.sh <task-id> -> post-report handling for one worker whose inbox report exists: prints the report, mirrors it to
# Jira, records usage, closes the pane. Shared by cloz-await (blocking) and the clozpi crew-inbox extension (push).
# Idempotent per report version: a second call for an unchanged report prints nothing (mtime marker in $CLOZ_DIR/done).
set -euo pipefail
. "$(dirname "$(readlink -f "$0")")/lib.sh"
here=$(dirname "$(readlink -f "$0")")
trap '' PIPE
# finish.sh --orphans (crew-inbox, every 5 min): each unmerged work in review gets the --orphan check below, under its task lock.
if [ "${1:-}" = --orphans ]; then
  for r in "$CLOZ_DIR"/review/*; do o=$(cat "$CLOZ_DIR/orchs/${r##*/}" 2>/dev/null) || o="" # another orchestrator pane's worker: its crew-inbox does it
    [ -n "$o" ] && [ -n "${HERDR_PANE_ID:-}" ] && [ "$o" != "$HERDR_PANE_ID" ] || [ ! -f "$r" ] || "$here/finish.sh" --orphan "${r##*/}" || true; done; exit 0; fi
# One finish.sh per task at a time (a worker and its review share review/<id>). This shell holds the lock itself (fd 7), so it is
# not released while finish.sh runs, whoever its parent is. 7>&- on what stays running after us.
case ${1:-} in --dead|--nolaunch|--nofix|--orphan|--accept) key=$(reviewed "$2") ;; *) key=$(reviewed "${1:-}") ;; esac
if [ "${CLOZ_FINISH_LOCK:-}" != "$key" ]; then mkdir -p "$CLOZ_DIR/locks"; exec 7>"$CLOZ_DIR/locks/$key"; flock 7; fi
unset CLOZ_FINISH_LOCK
# Review before merge: $CLOZ_DIR/review/<id> = a DONE not merged yet. Line 1 = the reviewed commit, line 2 (only when the
# review cannot approve it) = dead|nolaunch|rejected|conflict|held. held = the worker's last report was not a passing DONE: no
# older review merges, commits or re-reviews the work; only a new passing DONE (or the human) lifts it. wt.sh merge removes it; cloz-status reads it.
say() { echo "$*" 2>/dev/null || true; } # a reader that stopped early (grep -q) must not abort the bookkeeping
decision() { # review-id title context. Returns 1, and says why, when it could not be filed.
  local err o=${1%-review} w=""; [ ! -f "$CLOZ_DIR/review/$o" ] || w=" Work: $(head -1 "$CLOZ_DIR/review/$o") $(version "$o");" # what "accept" merges
  err=$("$here/decide.sh" new --from "$1" --title "$2" --ctx "$3$w" --opt "fix: respawn a worker on the findings" \
    --opt "accept: ship as is" --opt "drop: abandon the ticket" --rec fix 2>&1 >/dev/null) ||
    { say "ERROR: the decision \"$2\" could not be filed: $(echo "$err" | tail -1)"; return 1; }; }
unmerged() { echo "Not merged (answering accept merges it)"; }
version() { local v; v=$(stat -c %y "$CLOZ_DIR/inbox/$1.md" 2>/dev/null | tr -d ' ') || true; echo "${v:-0}"; } # id -> which report of the worker
wt() { (cd "$oroot" && CLOZ_ORCH_DIR=$CLOZ_DIR "$here/wt.sh" "$@"); } # cross-project: git work happens in the worker's repo
fixed() { cat "$CLOZ_DIR/fixof/$1" 2>/dev/null; } # fix-id -> the unmerged ticket whose branch it started from
held() { [ "$(sed -n 2p "$CLOZ_DIR/review/$1" 2>/dev/null)" = held ]; } # id
mark() { held "$1" || sed -i "1!d; 1a $2" "$CLOZ_DIR/review/$1"; } # id outcome
reviewing() { sed -n 's/^Commit: //p' "$CLOZ_DIR/briefs/$1-review.md" 2>/dev/null | tail -1; } # id -> the commit its review was briefed with
nolaunch() { # id why (a spawn exit code, or text): no review will run, so a human decides
  local m=""; [ ! -f "$CLOZ_DIR/review/$1" ] || { mark "$1" nolaunch; m="$(unmerged). "; }
  decision "$1-review" "Review of $1 could not be launched" "Review report: $CLOZ_DIR/inbox/$1-review.md. ${m}$(case $2 in [0-9]*) echo "cloz-spawn exit $2";; *) echo "$2";; esac)"; }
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
    "$here/policy-check.sh" "$review" 2>/dev/null 7>&- | grep '^note: ' || true # changed files outside Scope
    if [ -f "$CLOZ_DIR/review/$review" ]; then (. "$CLOZ_DIR/wt/$review.env"
      echo "Branch: $branch"; echo "Worktree: $path"; echo "Commit: $(head -1 "$CLOZ_DIR/review/$review")"
      if o=$(fixed "$review") && [ -f "$CLOZ_DIR/wt/$o.env" ]; then base=$(. "$CLOZ_DIR/wt/$o.env"; echo "$base")
        echo "It fixes $o, not merged yet: approving merges both, so review the whole diff."; fi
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
# A fix's branch starts at the ticket's: with the ticket's review record gone and that start not in the feature branch, the
# ticket's work was discarded (wt.sh drop), and merging the fix would bring it back.
discarded() { local o; o=$(fixed "$1") && [ ! -f "$CLOZ_DIR/review/$o" ] && [ -f "$CLOZ_DIR/wt/$1.env" ] &&
  (. "$CLOZ_DIR/wt/$1.env"; ! git -C "$oroot" merge-base --is-ancestor "$base" "feat/$feature"); }
# A fix is outdated when the ticket it fixes holds work (or a FAIL) that the approved commit does not carry.
outdated() { local o tip; ! discarded "$1" || return 0; o=$(fixed "$1") && [ -f "$CLOZ_DIR/review/$o" ] || return 1 # fix-id commit
  if ! held "$o" && tip=$(wt commit "$o" 2>&1 | tail -1) && git -C "$oroot" merge-base --is-ancestor "$tip" "$2"; then return 1; fi; }
# Merge approved work. Merging a fix merges the ticket it fixes, so both worktrees are dropped. Sets review= when a commit landed meanwhile.
merge_reviewed() { # id commit
  local mo tip o mc=0; o=$(fixed "$1") && [ -f "$CLOZ_DIR/review/$o" ] || o=""
  mo=$(wt merge "$1" "$2" 2>&1) || mc=$?
  if [ $mc != 0 ]; then mark "$1" conflict; [ -z "$o" ] || mark "$o" conflict; mo=$(echo "$mo" | tail -1); say "STATUS: BLOCKED (policy: $mo)"
    notify_human "Worker $1 approved but not merged" "$mo" "retry: respawn with the fix" "direct: do it directly" "drop: abandon"
    "$here/jira.sh" comment "$1" "cloz: worker BLOCKED (policy: $mo)" >/dev/null 2>&1 || true; return 0; fi
  say "MERGED: $1 (review DONE)."
  if ! wt drop "$1" >/dev/null 2>&1; then tip=$(wt commit "$1" 2>&1 | tail -1) || tip=$2
    if [ "$tip" != "$2" ]; then echo "$tip" > "$CLOZ_DIR/review/$1"; review=$1 # landed during the merge
      say "NOT MERGED: $tip landed on $1 during the merge; reviewing it."; fi; fi
  [ -n "$o" ] || return 0
  tip=$(wt commit "$o" 2>&1 | tail -1) || true; rm -f "$CLOZ_DIR/review/$o"
  if wt drop "$o" >/dev/null 2>&1; then say "MERGED: $o (with its fix $1)."
  else printf '%s\nheld\n' "$tip" > "$CLOZ_DIR/review/$o"; say "NOT MERGED: newer commits on $o stay on its branch."; fi; }
# finish.sh --accept <id> <commit> <report-version>: the human accepted a failed review (cloz-decide answer). Merges exactly the
# work that decision was about: never newer work.
if [ "${1:-}" = --accept ]; then id=$2 sha=$3; review=""
  [ -f "$CLOZ_DIR/review/$id" ] && [ -f "$CLOZ_DIR/wt/$id.env" ] || exit 0 # already merged or dropped
  oroot=$(cat "$CLOZ_DIR/roots/$id" 2>/dev/null || echo "$root")
  tip=$(wt commit "$id" 2>&1 | tail -1) || tip=""; head=$(head -1 "$CLOZ_DIR/review/$id")
  if [ ! -f "$CLOZ_DIR/panes/$id" ] && ! held "$id" && [ "$head" = "$sha" ] && [ "$tip" = "$sha" ] && [ "$(version "$id")" = "$4" ] && ! outdated "$id" "$sha"; then
    merge_reviewed "$id" "$sha"
  else say "NOT MERGED: $id has newer work than the report you answered about (by hand: cloz-wt merge $id)."
    if [ ! -f "$CLOZ_DIR/panes/$id" ] && ! held "$id" && [ "$head" = "$sha" ] && [ -n "$tip" ] && [ "$tip" != "$sha" ]; then echo "$tip" > "$CLOZ_DIR/review/$id"; review=$id; fi; fi
  [ -z "$review" ] || launch_review "$review"
  exit 0; fi
# finish.sh --orphan <id>: in review, but no reviewer runs, none is queued and nobody was asked (finish.sh was killed before the
# launch, or the worker died after its review ended): launch the review again (a failed launch files the decision).
if [ "${1:-}" = --orphan ]; then id=$2; r=$CLOZ_DIR/inbox/$2-review.md
  [ -f "$CLOZ_DIR/review/$id" ] && [ -f "$CLOZ_DIR/wt/$id.env" ] && [ -z "$(sed -n 2p "$CLOZ_DIR/review/$id")" ] || exit 0
  [ ! -f "$CLOZ_DIR/panes/$id" ] && [ ! -f "$CLOZ_DIR/panes/$id-review" ] || exit 0
  for q in "${CLOZ_HOME:-$HOME/.local/state/cloz}"/queue/*-"$id-review".json; do
    [ ! -f "$q" ] || [ "$(jq -r .ticket "$q")" != "$(readlink -f "$CLOZ_DIR/briefs/$id-review.md")" ] || exit 0; done
  for i in "$id" "$id-review"; do # a report not handled yet: its own finish.sh comes
    [ ! -f "$CLOZ_DIR/inbox/$i.md" ] || [ "$(cat "$CLOZ_DIR/done/$i" 2>/dev/null)" = "$(stat -c %Y "$CLOZ_DIR/inbox/$i.md")" ] || exit 0; done
  # a FAIL/BLOCKED verdict on this very commit was already asked about, or its automatic fix is under way
  ! { grep -qE '^STATUS: *(FAIL|BLOCKED)' "$r" 2>/dev/null && [ "$(reviewing "$id")" = "$(head -1 "$CLOZ_DIR/review/$id")" ]; } || exit 0
  oroot=$(cat "$CLOZ_DIR/roots/$id" 2>/dev/null || echo "$root")
  say "$id: in review with no reviewer; launching its review again."; launch_review "$id"; exit 0; fi
# finish.sh --nolaunch <review-id> <spawn-exit>: queue.sh could not launch a queued review. Exit 1 = no decision filed.
if [ "${1:-}" = --nolaunch ]; then nolaunch "${2%-review}" "$3"; exit; fi
# finish.sh --nofix <fix-id> <why>: queue.sh removed a queued automatic fix, so the ticket it fixes needs a human. Exit 1 = no decision.
if [ "${1:-}" = --nofix ]; then o=$(fixed "$2") && [ -f "$CLOZ_DIR/review/$o" ] || exit 0
  decision "$o-review" "Automatic fix of $o will not run" "Review report: $CLOZ_DIR/inbox/$o-review.md. $(unmerged). $3"; exit; fi
# finish.sh --dead <id>: the worker vanished with no report: close its pane and print the NOTIFY HUMAN payload.
#   Verified here (worker_gone in lib.sh), not by the caller: a live or just-started worker is never declared dead.
if [ "${1:-}" = --dead ]; then id=$2
  case $id in *.ready) rm -f "$CLOZ_DIR/panes/$id"; exit 0;; esac # old spawn.sh ready signal left in panes/: not a worker
  worker_gone "$id" || exit 0 # still alive or still starting: say nothing, close nothing (callers may be stale)
  close_worker_pane "$id" 7>&-
  "$here/emit.sh" worker.dead id="$id"
  o=$(reviewed "$id")
  if [ "$o" != "$id" ] && [ -f "$CLOZ_DIR/review/$o" ]; then mark "$o" dead
    if ! held "$o" && [ "$(reviewing "$o")" != "$(head -1 "$CLOZ_DIR/review/$o")" ]; then # it was reviewing an old commit
      echo "$id: agent gone, no report; reviewing the newer commit of $o"
      sed -i '1!d' "$CLOZ_DIR/review/$o"; oroot=$(cat "$CLOZ_DIR/roots/$o" 2>/dev/null || echo "$root"); launch_review "$o"
    elif decision "$id" "Review of $o died without a report" "Review report: $CLOZ_DIR/inbox/$id.md. $(unmerged)"; then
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
  # unmerged work: the fix's worktree is cut from its branch (wt.sh new reads fixof/, also when queued)
  [ ! -f "$CLOZ_DIR/review/$orig" ] || { mkdir -p "$CLOZ_DIR/fixof"; echo "$orig" > "$CLOZ_DIR/fixof/$fid"; }
  (cd "$oroot" && CLOZ_ORCH_DIR=$CLOZ_DIR "${CLOZ_SPAWN_CMD:-$here/spawn.sh}" "$prof" "$skill" "$fid" "$fix") >/dev/null 2>&1 9>&- || rc=$?
  case $rc in
    0) echo launched >> "$claim"; echo "AUTO FIX: launched $fid ($prof) for the failed review of $orig; do not start your own fix." ;;
    4) echo queued >> "$claim"; echo "AUTO FIX: queued $fid ($prof) for the failed review of $orig (it launches from the queue by itself); do not start your own fix." ;;
    *) if [ $rc -gt 128 ]; then note="Automatic fix $fid may already be launched (spawn killed): check it before respawning."; return 1; fi
      # refused: leave nothing behind that blocks a later fix (the worktree only if this spawn made it)
      [ "$had_wt" = 1 ] || [ ! -f "$CLOZ_DIR/wt/$fid.env" ] || (cd "$oroot" && CLOZ_ORCH_DIR=$CLOZ_DIR "$here/wt.sh" drop "$fid") >/dev/null 2>&1 || true
      rm -f "$fix" "$claim" "$CLOZ_DIR/fixof/$fid"; return 1 ;;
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
# Policy gate (policy-check.sh): a DONE whose diff adds a credential is blocked (nothing deleted); "note: " lines are only printed.
if [ -z "$why" ] && [ "$st" = DONE ]; then pc=0; hits=$("$here/policy-check.sh" "$id" 2>&1 7>&-) || pc=$?
  if [ $pc = 0 ]; then echo "$hits" | grep '^note: ' || true
  else why="policy violation: $(echo "$hits" | grep -v '^note: ' | tr '\n' ';' | cut -c1-300)"; echo "$hits"; fi; fi
# Profile's AUTO_REVIEW (unknown/missing profile = 1); CLOZ_AUTO_REVIEW=0 disables. Never for a review itself (loop guard, lib.sh reviewed).
prof=$(jq -r '.profile // empty' "$CLOZ_DIR/meta/$id.json" 2>/dev/null || true)
ar=$(eval "$("$here/profiles.sh" resolve "${prof:-_}" 2>/dev/null)"; echo "${p_auto_review:-1}") # subshell: leaves our variables alone
orig=$(reviewed "$id"); wants_review=0; review=""
[ "${CLOZ_AUTO_REVIEW:-1}" = 0 ] || [ "$ar" = 0 ] || [ "$orig" != "$id" ] || wants_review=1
oroot=$(cat "$CLOZ_DIR/roots/$orig" 2>/dev/null || echo "$root") # cross-project: git work happens in the worker's repo
[ ! -f "$CLOZ_DIR/review/$(fixed "$id")" ] && ! discarded "$id" || wants_review=1
# Work a review was briefed on and did not approve: relaunching the ticket with auto review off does not merge it unreviewed.
[ "$orig" != "$id" ] || [ ! -f "$CLOZ_DIR/review/$id" ] || [ ! -f "$CLOZ_DIR/briefs/$id-review.md" ] || wants_review=1 # a fix carries unapproved work: never merged unreviewed
# Worktree (wt.sh): a clean DONE that gets a review stays on its branch until that review says DONE; without one it is merged now.
if [ -z "$why" ] && [ "$st" = DONE ] && [ -f "$CLOZ_DIR/wt/$id.env" ]; then
  if [ $wants_review = 1 ]; then
    if sha=$(wt commit "$id" 2>&1 | tail -1); then mkdir -p "$CLOZ_DIR/review"; echo "$sha" > "$CLOZ_DIR/review/$id"; review=$id
      say "IN REVIEW: $id is not merged until its review says DONE; do not start its dependents."
    else why=$sha; fi
  else mc=0; mo=$(wt merge "$id" 2>&1) || mc=$?
    if [ $mc = 0 ]; then wt drop "$id" >/dev/null 2>&1 || true; else why=$(echo "$mo" | tail -1); fi; fi
elif [ $wants_review = 1 ] && [ -z "$why" ] && [ "$st" = DONE ]; then review=$id; fi
# The worker's latest word: anything but a passing DONE holds work that is in review. A blocked DONE is held even with no review:
# it is not done until merged (wt.sh merge) or a later DONE passes.
if [ "$orig" = "$id" ]; then
  if [ "$st" = DONE ] && [ -z "$why" ]; then [ -f "$CLOZ_DIR/wt/$id.env" ] || rm -f "$CLOZ_DIR/review/$id"
  elif [ -f "$CLOZ_DIR/review/$id" ]; then mark "$id" held
  elif [ "$st" = DONE ]; then mkdir -p "$CLOZ_DIR/review"; sha=$(wt commit "$id" 2>/dev/null | tail -1) || sha=""
    printf '%s\nheld\n' "${sha:--}" > "$CLOZ_DIR/review/$id"; fi; fi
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
  elif [ $ok = 1 ] && outdated "$orig" "$sha"; then o=$(fixed "$orig"); say "NOT MERGED: $o was discarded, or has work or a report that its fix $orig does not carry."
    mark "$orig" outdated; decision "$id" "Fix $orig approved, but $o changed or was discarded since it started" "Review report: $f. $(unmerged)" || true
  elif [ $ok = 1 ]; then merge_reviewed "$orig" "$sha"; fi fi
fi
if [ -n "$why" ]; then st=BLOCKED; echo "STATUS: BLOCKED (policy: $why)"
  [ "$orig" != "$id" ] && [ -f "$CLOZ_DIR/review/$orig" ] || # a rejected review of unmerged work files a decision below instead
  notify_human "Worker $id report blocked by policy" "$why" "retry: respawn with the fix" "direct: do it directly" "drop: abandon"; fi
# Jira mirror (no-op unless CLOZ_JIRA_PROJECT): DONE -> review, FAIL/BLOCKED -> one-line comment. Humans close.
case $st in
  DONE) "$here/jira.sh" move "$id" review "cloz: worker DONE" >/dev/null 2>&1 || true
    [ "$orig" = "$id" ] || [ $stale = 1 ] || "$here/progress.sh" "$orig" SIGO "review OK" >/dev/null 2>&1 || true ;; # a review's own DONE: one log line, nothing for the human
  FAIL|BLOCKED) if [ $stale = 1 ]; then :
    elif [ "$orig" != "$id" ] && [ -f "$CLOZ_DIR/review/$orig" ]; then # unmerged work: always ask, no automatic fix (yet)
      [ -z "$why" ] || mark "$orig" rejected
      # FAIL gets the one automatic fix, from the ticket's branch; anything else, or a second failure, asks the human
      [ "$st" = FAIL ] && [ -z "$why" ] && ! held "$orig" && auto_fix "$orig" "$f" 9>>"$CLOZ_DIR/fix.lock" ||
      decision "$id" "Review of $orig reported $st" "Review report: $f. $(unmerged)${note:+. $note}${why:+. $why}" || true
    elif [ -n "$why" ]; then :
    elif [ "$orig" != "$id" ]; then # an auto-review found problems: auto-fix on FAIL, else one decision for the human, with the review report path
      [ "$st" = FAIL ] && auto_fix "$orig" "$f" 9>>"$CLOZ_DIR/fix.lock" ||
      decision "$id" "Review of $orig reported $st" "Review report: $f${note:+. $note}" || true
    else notify_human "Worker $id reported $st" "See the report above." "retry: respawn with the fix" "direct: do it directly" "drop: abandon"; fi
    "$here/jira.sh" comment "$id" "cloz: worker $([ -n "$why" ] && echo "BLOCKED (policy: $why)" || sed -n 's/^STATUS: *//p' "$f" | head -1), see inbox report" >/dev/null 2>&1 || true ;;
esac
"$here/usage-log.sh" record "$id" 2>/dev/null || true # usage dataset (best effort)
case $st in DONE) ev=completed;; FAIL) ev=failed;; *) ev=blocked;; esac
"$here/emit.sh" worker.$ev id="$id" status="$st" reason="$why" report="$f" # dashboard event log: once per report version
close_worker_pane "$id" 7>&-
echo "$ver" > "$CLOZ_DIR/done/$id"
# Launched last: a re-review reuses this report's id, so its pane must already be closed.
if [ -n "$review" ]; then launch_review "$review"; fi # not `||`: that would switch errexit off inside
