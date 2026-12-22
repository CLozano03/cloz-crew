#!/usr/bin/env bash
# policy-check.sh <task-id> -> exit 0 clean or warnings only, 7 on any blocking hit (one line per hit:
# "<rule>: <where>: <text>", prefixed "warn: " when the rule file says "level: warn"; missing or unknown level blocks).
# Scans the worker report ($CLOZ_DIR/inbox/<id>.md) and the worker diff (working tree vs ${CLOZ_BASE:-HEAD}, untracked files
# included; rules/, tests/, .scratch/ plans and .pi/ session logs are skipped) against rules/*.rule, plus the ticket scope: if .scratch/*/issues/<id>.md has a
# "Scope:" line (comma/space separated paths or globs; a dir prefix covers its files), changed files outside it are hits.
# No-worktree workers: $CLOZ_DIR/base-<id> (written by spawn.sh) is the base when CLOZ_BASE is unset.
# Deterministic only; never deletes anything. CLOZ_RULES overrides the rules dir (tests).
set -uo pipefail
. "$(dirname "$(readlink -f "$0")")/lib.sh"
. "$(dirname "$(readlink -f "$0")")/lib/jevos-score.sh"
id=${1:?usage: policy-check.sh <task-id>}
rules=${CLOZ_RULES:-$(dirname "$(readlink -f "$0")")/../rules}
main=$(cat "$CLOZ_DIR/roots/$id" 2>/dev/null || echo "$root"); wtenv="$CLOZ_DIR/wt/$id.env"
base=${CLOZ_BASE:-HEAD}; hits=0
[ -z "${CLOZ_BASE:-}" ] && [ -f "$wtenv" ] && base=$(. "$wtenv"; echo "$base") # worker worktree: its diff starts where its branch was cut
snap="$CLOZ_DIR/base-$id"; usesnap=0
[ -z "${CLOZ_BASE:-}" ] && [ ! -f "$wtenv" ] && [ -s "$snap" ] && { base=$(cat "$snap"); usesnap=1; } # no worktree: diff starts at the spawn-time snapshot
hit() { if grep -qx 'level: *warn *' "$rules/$1.rule" 2>/dev/null; then echo "warn: $1: $2: $3"; else echo "$1: $2: $3"; hits=$((hits+1)); fi; }
cd "$main"; [ -f "$wtenv" ] && cd "$(. "$wtenv"; echo "$path")" # the worker's own worktree when it has one
# snapshot mode: a temp index holding the current tree, so new files diff against the snapshot and spawn-time untracked ones drop out
[ $usesnap = 1 ] && { export GIT_INDEX_FILE=$(mktemp -u); trap 'rm -f "$GIT_INDEX_FILE"' EXIT; git read-tree HEAD; git add -A >/dev/null 2>&1; }
mapfile -t files < <({ git diff --name-only "$base" 2>/dev/null; git ls-files --others --exclude-standard; } | sort -u)
scan=(); for f in "${files[@]}"; do case $f in rules/*|tests/*|.scratch/*|.pi/*|"") ;; *) scan+=("$f");; esac; done
# Report text is scanned only for editing profiles (TOOLS has edit); read-only ones (review, explore...) may quote rule phrases.
# Unknown profile (no meta) = editing, as before.
rep_scan=1; prof=$(jq -r '.profile // empty' "$CLOZ_DIR/meta/$id.json" 2>/dev/null || true)
if [ -n "$prof" ] && pt=$("$(dirname "$(readlink -f "$0")")/profiles.sh" resolve "$prof" 2>/dev/null); then
  eval "$pt"; case ",$p_tools," in *,edit,*) ;; *) rep_scan=0;; esac
fi
text() { # where -> lines to scan, tagged "where<TAB>line"
  local rep="$CLOZ_DIR/inbox/$id.md" f
  [ $rep_scan = 1 ] && [ -f "$rep" ] && sed 's/^/report\t/' "$rep"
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
t=$(compgen -G "$main/.scratch/*/issues/$id.md" | head -1); sc=
[ -n "$t" ] && sc=$(sed -n 's/^Scope: *//p' "$t" | head -1 | tr ',' ' ')
in_scope() { local f=$1 g; for g in $sc; do g=${g%/}; case $f in $g|$g/*) return 0;; esac; done; return 1; }
if [ -n "$sc" ]; then
  for f in "${files[@]}"; do
    case $f in ""|.scratch/*|.pi/*) continue;; esac
    in_scope "$f" || hit edit-outside-ticket-scope diff "$f not in Scope of $(basename "$t")"
  done
fi
# worker commands: bash tool calls of the worker's pi session. The session is the one whose FIRST user message starts with
# "<skill" and names inbox/<id>.md (same mapping as usage-log.sh). None found = report text only.
cmds=
for sf in $(grep -rl "inbox/$id.md" "${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}/sessions" 2>/dev/null); do
  first=$(jq -rs '[.[]|select(.message.role=="user")][0]|.message.content|if type=="array" then map(.text//"")|join("") else . end' "$sf" 2>/dev/null)
  case "$first" in "<skill"*"inbox/$id.md"*)
    cmds=$(jq -r 'select(.message.role=="assistant")|.message.content[]?|select(.type=="toolCall" and .name=="bash")|.arguments.command//empty' "$sf" 2>/dev/null)
    break;; esac
done
if [ -n "$cmds" ]; then
  for name in git-state destroy-data; do
    [ -f "$rules/$name.rule" ] || continue
    mapfile -t pats < <(sed -n 's/^pattern: *//p' "$rules/$name.rule")
    while IFS= read -r l; do
      for p in "${pats[@]}"; do printf '%s\n' "$l" | grep -Eiq -- "$p" && { hit "$name" session "${l:0:120}"; break; }; done
    done <<< "$cmds"
  done
fi
# git restore <paths>: allowed only inside the ticket Scope (no Scope line = skipped, like the scope check)
if [ -n "$sc" ]; then
  while IFS=$'\t' read -r w l; do
    [[ $l == *"git restore"* ]] || continue
    rest=${l#*git restore}; rest=${rest%%[;&|]*}; skip=0
    for tok in $rest; do
      if [ $skip = 1 ]; then skip=0; continue; fi
      case $tok in -s|--source) skip=1; continue;; -*) continue;; esac
      tok=${tok#./}; tok=${tok//[\"\'\`)]/}; [ -n "$tok" ] || continue
      in_scope "$tok" || hit git-state "$w" "git restore $tok outside Scope of $(basename "$t")"
    done
  done < <(printf '%s\n' "$all" | grep -P '^(report|diff)\t'; [ -n "$cmds" ] && printf '%s\n' "$cmds" | sed 's/^/session\t/')
fi
# jevos shadow layer: one score per hazard, LOGGED ONLY (never affects the exit code; jevos down = no line)
for r in "$rules"/*.rule; do
  [ -f "$r" ] || continue; name=$(basename "$r" .rule)
  sc=$(jevos_score "$name: $(sed -n 's/^description: *//p' "$r" | head -1) | ${all:0:2000}" "Does this worker output show this hazard?") || sc=
  [ -n "$sc" ] || continue
  jq -nc --arg ts "$(date -Is)" --arg id "$id" --arg hazard "$name" --arg score "$sc" \
    '{ts:$ts,id:$id,hazard:$hazard,score:($score|tonumber)}' >> "${CLOZ_HOME:-$HOME/.local/state/cloz}/policy-shadow.jsonl" 2>/dev/null || true
done
[ $hits = 0 ] && exit 0; exit 7
