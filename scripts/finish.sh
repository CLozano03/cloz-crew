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
  worker_gone "$id" || exit 0 # still alive or still starting: say nothing, close nothing (callers may be stale)
  close_worker_pane "$id"
  echo "$id: agent gone, no report"; notify_human "Worker $id died without a report" "No inbox report and no agent." "retry: cloz-spawn it again" "direct: do the ticket directly" "drop: abandon this ticket"; exit 0; fi
id=$1; f="$CLOZ_DIR/inbox/$id.md"
[ -s "$f" ] || { echo "$id: no report" >&2; exit 1; }
mkdir -p "$CLOZ_DIR/done"; ver=$(stat -c %Y "$f"); [ "$(cat "$CLOZ_DIR/done/$id" 2>/dev/null)" = "$ver" ] && exit 0
cat "$f"
st=$(sed -n 's/^STATUS: *\([A-Z]*\).*/\1/p' "$f" | head -1)
# Report gate: STATUS must be DONE|FAIL|BLOCKED; DONE needs an evidence line (EVIDENCE:/CHECKS:/COMMIT: with content). Else BLOCKED by policy.
why=""
case $st in
  DONE) grep -qE '^(EVIDENCE|CHECKS|COMMIT):[[:space:]]*[^[:space:]]' "$f" || why="DONE without evidence (EVIDENCE:/CHECKS:/COMMIT: line)" ;;
  FAIL|BLOCKED) ;;
  *) why="missing or invalid STATUS line (DONE|FAIL|BLOCKED)" ;;
esac
# Policy gate (rules/*.rule via policy-check.sh): a hit on a DONE report also blocks it (nothing deleted).
if [ -z "$why" ] && [ "$st" = DONE ]; then pc=0; hits=$("$here/policy-check.sh" "$id" 2>&1) || pc=$?
  [ $pc = 0 ] || { why="policy violation: $(echo "$hits" | tr '\n' ';' | cut -c1-300)"; echo "$hits"; }; fi
if [ -n "$why" ]; then st=BLOCKED; echo "STATUS: BLOCKED (policy: $why)"
  notify_human "Worker $id report blocked by policy" "$why" "retry: respawn with the fix" "direct: do it directly" "drop: abandon"; fi
# Jira mirror (no-op unless CLOZ_JIRA_PROJECT): DONE -> review, FAIL/BLOCKED -> one-line comment. Humans close.
case $st in
  DONE) "$here/jira.sh" move "$id" review "cloz: worker DONE" >/dev/null 2>&1 || true ;;
  FAIL|BLOCKED) [ -n "$why" ] || notify_human "Worker $id reported $st" "See the report above." "retry: respawn with the fix" "direct: do it directly" "drop: abandon"
    "$here/jira.sh" comment "$id" "cloz: worker $([ -n "$why" ] && echo "BLOCKED (policy: $why)" || sed -n 's/^STATUS: *//p' "$f" | head -1), see inbox report" >/dev/null 2>&1 || true ;;
esac
"$here/usage-log.sh" record "$id" 2>/dev/null || true # usage dataset (best effort)
close_worker_pane "$id"
echo "$ver" > "$CLOZ_DIR/done/$id"
