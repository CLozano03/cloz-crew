#!/usr/bin/env bash
# policy-check.sh <task-id> -> exit 0 clean, 7 on violation (one line per hit: "<rule>: <where>: <text>").
# Scans the worker report ($CLOZ_DIR/inbox/<id>.md) and the worker diff (working tree vs ${CLOZ_BASE:-HEAD}, untracked files
# included; rules/ and tests/ are skipped) against rules/*.rule, plus the ticket scope: if .scratch/*/issues/<id>.md has a
# "Scope:" line (comma/space separated paths or globs; a dir prefix covers its files), changed files outside it are hits.
# Deterministic only; never deletes anything. CLOZ_RULES overrides the rules dir (tests).
set -uo pipefail
. "$(dirname "$(readlink -f "$0")")/lib.sh"
id=${1:?usage: policy-check.sh <task-id>}
rules=${CLOZ_RULES:-$(dirname "$(readlink -f "$0")")/../rules}
base=${CLOZ_BASE:-HEAD}; hits=0
hit() { echo "$1: $2: $3"; hits=$((hits+1)); }
cd "$root"
mapfile -t files < <({ git diff --name-only "$base" 2>/dev/null; git ls-files --others --exclude-standard; } | sort -u)
scan=(); for f in "${files[@]}"; do case $f in rules/*|tests/*|"") ;; *) scan+=("$f");; esac; done
text() { # where -> lines to scan, tagged "where<TAB>line"
  local rep="$CLOZ_DIR/inbox/$id.md" f
  [ -f "$rep" ] && sed 's/^/report\t/' "$rep"
  for f in "${scan[@]}"; do printf 'diff\tFILE: %s\n' "$f"; done
  [ ${#scan[@]} -gt 0 ] && git diff -U0 "$base" -- "${scan[@]}" 2>/dev/null | grep '^+[^+]' | sed 's/^+//; s/^/diff\t/'
  for f in "${scan[@]}"; do git ls-files --error-unmatch "$f" >/dev/null 2>&1 || { [ -f "$f" ] && sed "s/^/diff\t/" "$f"; }; done
}
all=$(text)
for r in "$rules"/*.rule; do
  [ -f "$r" ] || continue; name=$(basename "$r" .rule)
  mapfile -t pats < <(sed -n 's/^pattern: *//p' "$r")
  while IFS=$'\t' read -r w l; do
    for p in "${pats[@]}"; do printf '%s\n' "$l" | grep -Eiq -- "$p" && { hit "$name" "$w" "${l:0:120}"; break; }; done
  done <<< "$all"
done
# computed scope check
t=$(compgen -G ".scratch/*/issues/$id.md" | head -1)
if [ -n "$t" ]; then
  sc=$(sed -n 's/^Scope: *//p' "$t" | head -1 | tr ',' ' ')
  if [ -n "$sc" ]; then
    for f in "${files[@]}"; do
      [ -z "$f" ] && continue; in=0
      for g in $sc; do g=${g%/}; case $f in $g|$g/*) in=1;; esac; done
      [ $in = 1 ] || hit edit-outside-ticket-scope diff "$f not in Scope of $(basename "$t")"
    done
  fi
fi
[ $hits = 0 ] && exit 0; exit 7
