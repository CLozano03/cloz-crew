#!/usr/bin/env bash
# claude-dirs.sh [SETTINGS_JSON] -> merge the dirs Claude Code may touch without the "external directory" prompt
# into .permissions.additionalDirectories (idempotent). Sources: config/claude-dirs.json + your own list in
# ~/.config/cloz/claude-dirs.json (same format, outside the repo; ~ expands) + every git repo directly under $HOME. Anything else still prompts. Origin of the prompt: Claude Code itself (not pi): see docs/GUIDE.md.
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
s=${1:-$HOME/.claude/settings.json}; [ -f "$s" ] || echo '{}' > "$s"
repos=$( (for g in "$HOME"/*/.git; do [ -e "$g" ] && dirname "$g"; done; true) | jq -R . | jq -s .) # no match -> literal glob, skipped by -e
mine=$HOME/.config/cloz/claude-dirs.json; [ -f "$mine" ] || mine=/dev/null
jq --argjson r "$repos" --slurpfile a "$here/../config/claude-dirs.json" --slurpfile m "$mine" \
  '.permissions.additionalDirectories=((.permissions.additionalDirectories//[])+($a[0]+($m[0]//[])|map(sub("^~";env.HOME)))+$r|unique)' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
