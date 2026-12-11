#!/usr/bin/env bash
# Remove pre-rename links (sdd-*, orchestrate, ...) that pointed into this repo.
for d in ~/.claude/skills ~/.agents/skills ~/.local/bin; do find "$d/" -maxdepth 1 -type l \( -lname "*/cloz-skills/*" -o -lname "*/cloz-crew/*" \) ! -name "cloz-*" -delete 2>/dev/null; done
# Symlink repo skills into the agent skill dirs (repo = single source of truth).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
for dest in ~/.claude/skills ~/.agents/skills; do mkdir -p "$dest"
  for s in "$here"/skills/*/; do ln -sfn "${s%/}" "$dest/$(basename "$s")"; done; done
# Commands: drop stale cloz-* links into this repo (removed/renamed scripts), then link every script except the lib.
mkdir -p ~/.local/bin; find ~/.local/bin/ -maxdepth 1 -type l -name 'cloz-*' -lname "*/cloz-crew/scripts/*" -delete
for f in "$here"/scripts/*.sh; do n=$(basename "$f" .sh); [ "$n" = lib ] || ln -sfn "$f" ~/.local/bin/cloz-$n; done
# Merge disposable-cleanup allow rules into Claude Code settings (idempotent, keeps existing rules).
s=~/.claude/settings.json; [ -f "$s" ] || echo '{}' > "$s"
jq --slurpfile a "$here/config/claude-allow.json" '.permissions.allow=((.permissions.allow//[])+$a[0]|unique)' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
# Merge extra allowed directories (agents may touch these outside their worktree). ~ expands at install time.
jq --slurpfile a "$here/config/claude-dirs.json" '.permissions.additionalDirectories=((.permissions.additionalDirectories//[])+($a[0]|map(sub("^~";env.HOME)))|unique)' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
# Personal pi harness launcher: `clozpi` (own config dir ~/.cloz-pi/agent).
ln -sfn "$here/pi/bin/clozpi" ~/.local/bin/clozpi
# Dedicated pi runtime for clozpi (independent of gentle-shell's pinned pi).
npm install --silent --prefix ~/.cloz-pi/runtime @earendil-works/pi-coding-agent@1.8.0
# ponytail (lightweight pi package) in clozpi's settings.json: workers inherit it via PI_CODING_AGENT_DIR.
s_pi=~/.cloz-pi/agent/settings.json
[ -f "$s_pi" ] && jq '.packages=((.packages//[])+["git:github.com/DietrichGebert/ponytail"]|unique)' "$s_pi" > "$s_pi.tmp" && mv "$s_pi.tmp" "$s_pi"
# Background shell jobs (bg_run/bg_status): long commands run detached so the model stays free to answer. See docs/STEERING.md.
PI_CODING_AGENT_DIR=~/.cloz-pi/agent ~/.cloz-pi/runtime/node_modules/.bin/pi install npm:pi-background-tasks
# /context: context-window usage by category + hidden injections (system prompt, tool defs).
PI_CODING_AGENT_DIR=~/.cloz-pi/agent ~/.cloz-pi/runtime/node_modules/.bin/pi install npm:pi-context-view
# Vim prompt editor (third-party pi package), registered in clozpi's settings.json.
# Installed on disk only; pi/extensions/vim.ts loads it (a package would fight over the single editor slot).
npm install --silent --prefix ~/.cloz-pi/agent/npm @jadelclemens/pi-vim
# Herdr sidebar status (working/blocked/idle) for clozpi: herdr's pi bridge only lives in ~/.pi/agent, copy it here.
if [ -f ~/.pi/agent/extensions/herdr-agent-state.ts ]; then
  mkdir -p ~/.cloz-pi/agent/extensions
  cp ~/.pi/agent/extensions/herdr-agent-state.ts ~/.cloz-pi/agent/extensions/herdr-agent-state.ts
fi
# Local decision model (jevos): free, no provider. Downloads ~650 MB once; set CLOZ_SKIP_JEVOS=1 to skip.
"$here/scripts/jevos.sh" install
