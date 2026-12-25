#!/usr/bin/env bash
# tidy-check.sh [repo] -> one line: does this repo need the `tidy` profile? Read-only; never spawns. On SUGGESTED it also prints a
# NOTIFY HUMAN payload so the orchestrator asks "launch tidy?" (ask_user_question) and spawns only on yes.
# Rule: suggested when branches merged or gone (each counted once) >= 3, or uncommitted files >= 10.
set -uo pipefail
cd "${1:-.}" 2>/dev/null && git rev-parse --git-dir >/dev/null 2>&1 || { echo "tidy-check: not a git repo"; exit 0; }
def=$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||'); [ -n "$def" ] || def=$(git branch --list main master | tr -d '* ' | head -1)
dirty=$(git status --porcelain | wc -l)
merged=$(git branch --merged "${def:-HEAD}" --format='%(refname:short)' | grep -vxF "${def:-}" | wc -l)
gone=$(git branch -vv | grep -c ': gone\]')
stale=$({ git branch --merged "${def:-HEAD}" --format='%(refname:short)'; LC_ALL=C git for-each-ref --format='%(refname:short) %(upstream:track)' refs/heads | sed -n 's/ \[gone\]$//p'; } | grep -vxF "${def:-}" | sort -u | wc -l)
days=$(( ( $(date +%s) - $(git log -1 --format=%ct 2>/dev/null || date +%s) ) / 86400 ))
state="repo: $dirty uncommitted files, $merged local branches already merged into ${def:-main}, $gone branches with deleted upstream, last commit $days days ago"
v=ok; sug=0; [ "$stale" -ge 3 ] || [ "$dirty" -ge 10 ] && { sug=1; v="SUGGESTED: cloz-spawn tidy cloz-tidy tidy-$(date +%m%d)"; }
printf 'tidy-check: %s (%d dirty, %d merged, %d gone, %dd)\n' "$v" "$dirty" "$merged" "$gone" "$days"
[ $sug = 1 ] && { . "$(dirname "$(readlink -f "$0")")/lib.sh"; notify_human "Lanzamos tidy? (limpiar ramas y WIP)" "$state" \
  "yes: lanzar tidy; primero hace inventario y pide tu aprobacion antes de tocar nada" "later: no ahora" "never: no volver a sugerirlo"; }
exit 0
