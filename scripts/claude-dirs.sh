#!/usr/bin/env bash
# claude-dirs.sh [SETTINGS_JSON] -> merge the dirs Claude Code may touch without the "external directory" prompt
# into .permissions.additionalDirectories (idempotent). Sources: config/claude-dirs.json (~ expands) + every git repo
# directly under $HOME. Anything else still prompts. Origin of the prompt: Claude Code itself (not pi): see docs/GUIDE.md.
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
s=${1:-$HOME/.claude/settings.json}; [ -f "$s" ] || echo '{}' > "$s"
repos=$( (for g in "$HOME"/*/.git; do [ -e "$g" ] && dirname "$g"; done; true) | jq -R . | jq -s .) # no match -> literal glob, skipped by -e
jq --argjson r "$repos" --slurpfile a "$here/../config/claude-dirs.json" \
  '.permissions.additionalDirectories=((.permissions.additionalDirectories//[])+($a[0]|map(sub("^~";env.HOME)))+$r|unique)' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
