#!/usr/bin/env bash
# finish.sh <task-id> -> post-report handling for one worker whose inbox report exists: prints the report, mirrors it to
# Jira, records usage, closes the pane. Shared by cloz-await (blocking) and the clozpi crew-inbox extension (push).
# Idempotent per report version: a second call for an unchanged report prints nothing (mtime marker in $CLOZ_DIR/done).
set -euo pipefail
. "$(dirname "$(readlink -f "$0")")/lib.sh"
here=$(dirname "$(readlink -f "$0")")
# finish.sh --dead <id>: the worker vanished with no report: close its pane and print the NOTIFY HUMAN payload.
#   Verified here (worker_gone in lib.sh), not by the caller: a live or just-started worker is never declared dead.
if [ "${1:-}" = --dead ]; then id=$2
  case $id in *.ready) rm -f "$CLOZ_DIR/panes/$id"; exit 0;; esac # old spawn.sh ready signal left in panes/: not a worker
  worker_gone "$id" || exit 0 # still alive or still starting: say nothing, close nothing (callers may be stale)
  close_worker_pane "$id"
  "$here/emit.sh" worker.dead id="$id"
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
# Worktree merge (wt.sh): a clean DONE is merged into feat/<feature> and its worktree+branch dropped; a conflict blocks it (worktree kept).
if [ -z "$why" ] && [ "$st" = DONE ] && [ -f "$CLOZ_DIR/wt/$id.env" ]; then mc=0; mo=$("$here/wt.sh" merge "$id" 2>&1) || mc=$?
  if [ $mc = 0 ]; then "$here/wt.sh" drop "$id" >/dev/null 2>&1 || true; else why=$(echo "$mo" | tail -1); fi; fi
if [ -n "$why" ]; then st=BLOCKED; echo "STATUS: BLOCKED (policy: $why)"
  notify_human "Worker $id report blocked by policy" "$why" "retry: respawn with the fix" "direct: do it directly" "drop: abandon"; fi
# Jira mirror (no-op unless CLOZ_JIRA_PROJECT): DONE -> review, FAIL/BLOCKED -> one-line comment. Humans close.
case $st in
  DONE) "$here/jira.sh" move "$id" review "cloz: worker DONE" >/dev/null 2>&1 || true
    [ "${id%-review}" = "$id" ] || "$here/progress.sh" "${id%-review}" SIGO "review OK" >/dev/null 2>&1 || true ;; # a review's own DONE: one log line, nothing for the human
  FAIL|BLOCKED) if [ -n "$why" ]; then :
    elif [ "${id%-review}" != "$id" ]; then # an auto-review found problems: auto-fix on FAIL, else one decision for the human, with the review report path
      [ "$st" = FAIL ] && auto_fix "${id%-review}" "$f" 9>>"$CLOZ_DIR/fix.lock" ||
      "$here/decide.sh" new --from "$id" --title "Review of ${id%-review} reported $st" --ctx "Review report: $f${note:+. $note}" \
        --opt "fix: respawn a worker on the findings" --opt "accept: ship as is" --opt "drop: abandon the ticket" --rec fix >/dev/null 2>&1 || true
    else notify_human "Worker $id reported $st" "See the report above." "retry: respawn with the fix" "direct: do it directly" "drop: abandon"; fi
    "$here/jira.sh" comment "$id" "cloz: worker $([ -n "$why" ] && echo "BLOCKED (policy: $why)" || sed -n 's/^STATUS: *//p' "$f" | head -1), see inbox report" >/dev/null 2>&1 || true ;;
esac
"$here/usage-log.sh" record "$id" 2>/dev/null || true # usage dataset (best effort)
case $st in DONE) ev=completed;; FAIL) ev=failed;; *) ev=blocked;; esac
"$here/emit.sh" worker.$ev id="$id" status="$st" reason="$why" report="$f" # dashboard event log: once per report version
close_worker_pane "$id"
echo "$ver" > "$CLOZ_DIR/done/$id"
# Auto review (roadmap #8): a DONE that passed both gates launches ONE review worker, once per report version (the done marker above).
# Never for a review itself (-review id loop guard) or a profile with AUTO_REVIEW=0 (unknown/missing profile = 1). CLOZ_AUTO_REVIEW=0 disables. Quota/queue/budget apply (QUEUED is fine).
prof=$(jq -r '.profile // empty' "$CLOZ_DIR/meta/$id.json" 2>/dev/null || true)
ar=$(eval "$("$here/profiles.sh" resolve "${prof:-_}" 2>/dev/null)"; echo "${p_auto_review:-1}") # subshell: leaves our variables alone
if [ "$st" = DONE ] && [ "${CLOZ_AUTO_REVIEW:-1}" != 0 ] && [ "$ar" != 0 ] && [ "${id%-review}" = "$id" ]; then
  tk=$(ls "$root"/.scratch/*/issues/"$id".md 2>/dev/null | head -1 || true)
  mkdir -p "$CLOZ_DIR/briefs"; b="$CLOZ_DIR/briefs/$id-review.md"
  { echo "Review the work of task $id. Do not fix anything; report findings."
    echo "Ticket (spec is its sibling spec.md): ${tk:-not found for $id; ask via the report}"
    echo "Worker report: $f"; grep -E '^(COMMIT|EVIDENCE):' "$f" | head -3 || true
    echo "Review the commit/diff named above against the ticket. STATUS: DONE if OK, FAIL with findings otherwise."; } > "$b"
  # The brief lives outside the repo so it cannot be a .scratch ticket: documented escape CLOZ_ANY_TICKET=1 (ticket-check.sh), this call only.
  CLOZ_ANY_TICKET=1 "${CLOZ_SPAWN_CMD:-$here/spawn.sh}" review code-review "$id-review" "$b" >/dev/null 2>&1 || true
fi
