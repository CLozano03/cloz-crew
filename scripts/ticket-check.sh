#!/usr/bin/env bash
# ticket-check.sh [ticket-file|issues-dir|feature-name]... -> exit 0 when every ticket looks like the output of /to-tickets, else 6 with one reason per line.
# Deterministic gate for "workers only execute real tickets". Used by cloz-spawn (before any gate or pane) and by the orchestrator
# right after /to-tickets. It checks SHAPE, not quality. A ticket is valid when:
#   1. it is a file named NN-*.md under .scratch/<feature>/issues/ (the layout /to-tickets writes for local files)
#   2. it has a "Blocked by" line (a ticket may say "None (can start immediately)", but it must declare its edges);
#      every number on it is a ticket of the same issues/ dir, and following them never loops
#   3. it has at least one acceptance criterion checkbox ("- [ ]" or "- [x]")
#   4. spec.md exists in the parent of issues/ (.scratch/<feature>/spec.md)
#   5. spec and tickets were approved by the human: .scratch/<feature>/.approved has both lines (cloz-phase approve)
#      (4 and 5 do not apply to the one ticket of .scratch/small-<slug>/, nor to the fix tickets cloz-finish filed for it)
#   6. a "**Review:** no" line, if any, gives its reason: "**Review:** no (why)"
# Escape hatch for a deliberate exception: CLOZ_ANY_TICKET=1 (prints a warning, exits 0). Never set it by habit.
set -uo pipefail
S0=$(readlink -f "$0")
if [ $# -eq 0 ]; then # no argument: the current feature (see lib.sh current_issues_dir)
  d=$(. "$(dirname "$(readlink -f "$0")")/lib.sh" && current_issues_dir) || exit 2
  set -- "$d"
fi
[ "${CLOZ_ANY_TICKET:-0}" = 1 ] && { echo "warning: ticket check skipped (CLOZ_ANY_TICKET=1)" >&2; exit 0; }
bad=0
blockers() { # file: the same numbers lib/status.mts reads
  local l; l=$(grep -im1 'blocked by' "$1") || return 0
  [[ ${l,,} == *none* ]] || grep -ow '[0-9][0-9]' <<<"${l#*:}"; }
# Depth-first from one ticket; uses check_edges' `seen` (1 = on the current path, 2 = already fine).
walk() { # dir number file
  local b f found r=0
  seen[$2]=1
  for b in $(blockers "$3"); do
    found=; for f in "$1/$b".md "$1/$b"[!0-9]*.md; do [ -f "$f" ] && { found=$f; break; }; done
    if [ -z "$found" ]; then echo "$3: blocked by $b, but there is no ticket $b"; r=1
    elif [ "${seen[$b]:-}" = 1 ]; then echo "$3: dependency cycle: blocked by $b, which already waits for $2"; r=1
    elif [ -z "${seen[$b]:-}" ]; then walk "$1" "$b" "$found" || r=1; fi
  done
  seen[$2]=2; return $r; }
check_edges() { # file
  local -A seen=(); local n=${1##*/}; walk "${1%/*}" "${n%%[!0-9]*}" "$1"; }
others() { # issues dir, ticket name: how many other tickets it holds, not counting fixes cloz-finish filed (fixes/ claims)
  local d=$1 f state n=0 name
  for f in "$d"/[0-9][0-9]*.md; do
    name=${f##*/}
    [ -e "$f" ] && [ "$name" != "$2" ] || continue
    grep -q "^Fix-of: .*/${d#"${d%/.scratch/*}/"}/" "$f" \
      && state=$(cd "$d" && . "$(dirname "$S0")/lib.sh" && echo "$CLOZ_DIR") \
      && grep -qs -- " ${name%.md}\$" "$state"/fixes/* && continue
    n=$((n+1))
  done
  echo $n; }
small() { [[ $1 == */.scratch/small-*/issues ]] && [ "$(others "$1" "$2")" = "$3" ]; } # a small-<slug> feature with $3 tickets besides $2
# --first <issues-dir> <ticket-name>: the same question for pi/extensions/guard.ts, before the ticket is written
[ "${1:-}" != --first ] || { small "$2" "$3" 0; exit; }
check() { # file
  local f=$1 abs; abs=$(readlink -f "$f" 2>/dev/null || echo "$f")
  [ -f "$f" ] || { echo "$f: not a file"; return 1; }
  case $abs in */.scratch/*/issues/[0-9][0-9]*.md) ;; *) echo "$f: not under .scratch/<feature>/issues/NN-*.md; create it with /to-tickets"; return 1;; esac
  local r=0
  if ! small "${abs%/*}" "" 1; then
  [ -f "$(dirname "$(dirname "$abs")")/spec.md" ] || { echo "$f: no spec.md next to issues/ (write the spec first)"; r=1; }
  local ap; ap=$(dirname "$(dirname "$abs")")/.approved
  { grep -qx spec "$ap" && grep -qx tickets "$ap"; } 2>/dev/null || { echo "$f: spec/tickets not approved (cloz-phase approve spec|tickets, after the human approves)"; r=1; }
  fi
  grep -qi 'blocked by' "$f" || { echo "$f: no 'Blocked by' line (declare edges, or 'None (can start immediately)')"; r=1; }
  check_edges "$abs" || r=1
  grep -qE '^[[:space:]]*- \[[ xX]\]' "$f" || { echo "$f: no acceptance criteria checkbox ('- [ ] ...')"; r=1; }
  # same pattern as lib/spawn.mts: a waived review needs its reason
  grep -E '^\*\*Review:\*\* no\b' "$f" | grep -qvE '^\*\*Review:\*\* no \(.*[^[:space:])].*\)[[:space:]]*$' && { echo "$f: '**Review:** no' needs a reason: '**Review:** no (why)'"; r=1; }
  return $r; }
for a in "$@"; do
  # a bare word that is not a file or dir = a feature name under .scratch/
  if [ ! -e "$a" ] && [[ $a != */* ]]; then a=$(. "$(dirname "$(readlink -f "$0")")/lib.sh" && current_issues_dir "$a") || { bad=1; continue; }; fi
  if [ -d "$a" ]; then
    shopt -s nullglob; fs=("$a"/[0-9]*.md); shopt -u nullglob
    [ ${#fs[@]} -gt 0 ] || { echo "$a: no NN-*.md tickets"; bad=1; continue; }
    for f in "${fs[@]}"; do check "$f" || bad=1; done
  else check "$a" || bad=1; fi
done
[ $bad = 0 ] || { echo "ticket check failed: tickets must come from /to-tickets (see skills/cloz-plan/SKILL.md)" >&2; exit 6; }
exit 0
