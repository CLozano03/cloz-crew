#!/usr/bin/env bash
# phase.sh approve spec|tickets [feature] | show [feature] -> records the human's approval of a planning step in .scratch/<feature>/.approved.
# Gates: ticket-check (so cloz-spawn) needs both lines; guard.ts blocks writing issues/ before "tickets", and blocks `approve`
# unless an ask_user_question form was answered since the last approval. "tickets" = the printed breakdown was approved (before files are written).
set -euo pipefail
here=$(dirname "$(readlink -f "$0")"); . "$here/lib.sh"
cmd=${1:-show}; step=${2:-}
[ "$cmd" = approve ] || { shift $(( $# > 0 )); step=${1:-}; }
case $cmd in
  approve) feat=${3:-};;
  show) feat=${1:-};;
  *) echo "usage: cloz-phase approve spec|tickets [feature] | show [feature]" >&2; exit 2;;
esac
d=$(current_issues_dir "$feat" 2>/dev/null) || d=$(compgen -G "$root/.scratch/${feat:-*}/" | head -1 || true)
case ${d%/} in */issues) d=$(dirname "$d");; esac
if [ -z "$d" ] && [ -n "$feat" ]; then d="$root/.scratch/$feat"; fi
[ -d "${d:-}" ] || { echo "no feature dir (.scratch/<feature>/): pass the feature name" >&2; exit 2; }
f=$d/.approved
if [ "$cmd" = show ]; then echo "$(basename "$d"): $(tr '\n' ' ' < "$f" 2>/dev/null || true)"; exit 0; fi
case $step in
  spec) [ -f "$d/spec.md" ] || { echo "no spec.md in $d: write it first" >&2; exit 6; };;
  tickets) grep -qx spec "$f" 2>/dev/null || { echo "approve spec first" >&2; exit 6; };;
  *) echo "usage: cloz-phase approve spec|tickets [feature]" >&2; exit 2;;
esac
grep -qx "$step" "$f" 2>/dev/null || echo "$step" >> "$f"
echo "approved $step ($(basename "$d"))"
