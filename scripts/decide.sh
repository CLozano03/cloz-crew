#!/usr/bin/env bash
# decide.sh new|list|answer -> ONE global decision inbox for every agent/project (the human reads only this).
#   new --from A --title T [--urgency now|today|whenever] [--project P] [--ctx TEXT] --opt "A: ..." --opt "B: ..." [--rec A] [--default TEXT]
#   list [--all]     open decisions, most urgent first (--all adds answered)
#   answer <id> TEXT records the human's answer; the asking agent reads done/<id>.md
set -euo pipefail
D="${CLOZ_HOME:-$HOME/.local/state/cloz}/decisions"; mkdir -p "$D/done"
cmd=${1:-}; shift || true
case $cmd in
new)
  from= title= urg=today proj= ctx= rec= def= opts=()
  while [ $# -gt 0 ]; do case $1 in
    --from) from=$2;; --title) title=$2;; --urgency) urg=$2;; --project) proj=$2;;
    --ctx) ctx=$2;; --opt) opts+=("$2");; --rec) rec=$2;; --default) def=$2;;
    *) echo "unknown flag $1" >&2; exit 2;; esac; shift 2; done
  [ -n "$from" ] && [ -n "$title" ] && [ ${#opts[@]} -ge 2 ] || { echo "need --from, --title and >=2 --opt" >&2; exit 2; }
  case $urg in now|today|whenever) ;; *) echo "urgency must be now|today|whenever" >&2; exit 2;; esac
  id=$(date +%Y%m%d-%H%M%S)-$from-$RANDOM
  { echo "id: $id"; echo "from: $from"; echo "project: ${proj:-none}"; echo "urgency: $urg"
    echo "status: open"; echo "created: $(date -Is)"; echo "title: $title"; echo "---"
    echo "$ctx"; echo; echo "options:"; printf -- '- %s\n' "${opts[@]}"
    echo "recommended: ${rec:-none}"; echo "default_if_ignored: ${def:-none}"; } > "$D/$id.md"
  echo "$id";;
list)
  shopt -s nullglob; files=("$D"/*.md); [ "${1:-}" = --all ] && files+=("$D"/done/*.md)
  [ ${#files[@]} = 0 ] && { echo none; exit 0; }
  for f in "${files[@]}"; do
    u=$(sed -n 's/^urgency: //p;' "$f" | head -1); r=3; case $u in now) r=1;; today) r=2;; esac
    echo "$r $(basename "$f" .md) [$u] $(sed -n 's/^from: //p' "$f" | head -1): $(sed -n 's/^title: //p' "$f" | head -1)"
  done | sort | cut -d' ' -f2-;;
answer)
  f="$D/${1:?id}.md"; [ -f "$f" ] || { echo "no open decision $1" >&2; exit 1; }
  sed -i 's/^status: open/status: answered/' "$f"; { echo "answer: ${2:?text}"; echo "answered: $(date -Is)"; } >> "$f"
  mv "$f" "$D/done/"; echo "ok";;
*) sed -n '2,6p' "$0"; exit 2;;
esac
