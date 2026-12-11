#!/usr/bin/env bash
# tidy-check.sh [repo] -> one line: does this repo need the `tidy` profile? Read-only; never spawns. On SUGGESTED it also prints a
# NOTIFY HUMAN payload so the orchestrator asks "launch tidy?" (ask_user_question) and spawns only on yes.
# Counts come from git; the local model (cloz-jevos) turns them into P(yes). THRESHOLD (default 0.7) marks "suggested".
set -uo pipefail
cd "${1:-.}" 2>/dev/null && git rev-parse --git-dir >/dev/null 2>&1 || { echo "tidy-check: not a git repo"; exit 0; }
def=$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||'); [ -n "$def" ] || def=$(git branch --list main master | tr -d '* ' | head -1)
dirty=$(git status --porcelain | wc -l)
merged=$(git branch --merged "${def:-HEAD}" --format='%(refname:short)' | grep -vxF "${def:-}" | wc -l)
gone=$(git branch -vv | grep -c ': gone\]')
days=$(( ( $(date +%s) - $(git log -1 --format=%ct 2>/dev/null || date +%s) ) / 86400 ))
state="repo: $dirty uncommitted files, $merged local branches already merged into ${def:-main}, $gone branches with deleted upstream, last commit $days days ago"
p=$(cloz-jevos ask "$state" "Does this git repository need cleanup?" 2>/dev/null | tail -1)
case "$p" in [01]|[01].[0-9]*) ;; *) echo "tidy-check: $dirty dirty, $merged merged, $gone gone (model unavailable, no score)"; exit 0;; esac
v=ok; sug=0; awk -v p="$p" -v t="${THRESHOLD:-0.7}" 'BEGIN{exit !(p>=t)}' && { sug=1; v="SUGGESTED: cloz-spawn tidy cloz-tidy tidy-$(date +%m%d)"; }
printf 'tidy-check: %.2f %s (%d dirty, %d merged, %d gone, %dd)\n' "$p" "$v" "$dirty" "$merged" "$gone" "$days"
[ $sug = 1 ] && { . "$(dirname "$(readlink -f "$0")")/lib.sh"; notify_human "Lanzamos tidy? (limpiar ramas y WIP)" "$state" \
  "yes: lanzar tidy; primero hace inventario y pide tu aprobacion antes de tocar nada" "later: no ahora" "never: no volver a sugerirlo"; }
exit 0
