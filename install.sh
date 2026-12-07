#!/usr/bin/env bash
# Symlink repo skills into the agent skill dirs (repo = single source of truth).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
for dest in ~/.claude/skills ~/.agents/skills; do mkdir -p "$dest"
  for s in "$here"/skills/*/; do ln -sfn "${s%/}" "$dest/$(basename "$s")"; done; done
mkdir -p ~/.local/bin; for f in "$here"/scripts/*.sh; do ln -sfn "$f" ~/.local/bin/sdd-$(basename "$f" .sh); done
# Merge disposable-cleanup allow rules into Claude Code settings (idempotent, keeps existing rules).
s=~/.claude/settings.json; [ -f "$s" ] || echo '{}' > "$s"
jq --slurpfile a "$here/config/claude-allow.json" '.permissions.allow=((.permissions.allow//[])+$a[0]|unique)' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
