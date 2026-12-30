#!/usr/bin/env bash
# bootstrap.sh [--check]: idempotent install. --check only reports missing dependencies (installs nothing, exit 1 if any).
# Without a user systemd it warns; everything else still installs.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
missing=(); for t in jq npm node git python3 find ln; do command -v "$t" >/dev/null || missing+=("$t"); done
[ ${#missing[@]} -eq 0 ] || { echo "bootstrap: missing required tool(s): ${missing[*]}" >&2; exit 1; }
node -e 'const [a, b] = process.versions.node.split(".").map(Number); process.exit(a > 22 || (a === 22 && b >= 18) ? 0 : 1)' ||
  { echo "bootstrap: Node 22.18 or newer is needed (found $(node --version))" >&2; exit 1; }
command -v herdr >/dev/null || echo "bootstrap: WARNING herdr not found, workers cannot run without it: curl -fsSL https://herdr.dev/install.sh | sh" >&2
systemd=0; command -v systemctl >/dev/null && systemctl --user show-environment >/dev/null 2>&1 && systemd=1
[ "$systemd" = 1 ] || echo "bootstrap: WARNING no user systemd; the heartbeat timer and the worker memory cap are unavailable" >&2
if [ "${1:-}" = --check ]; then echo "bootstrap: all dependencies present"; exit 0; fi
need() { "$@" || { echo "bootstrap: package install failed: $*" >&2; exit 1; }; }
# Remove pre-rename links (sdd-*, orchestrate, ...) that pointed into this repo.
for d in ~/.claude/skills ~/.agents/skills ~/.local/bin; do find "$d/" -maxdepth 1 -type l \( -lname "*/cloz-skills/*" -o -lname "*/cloz-crew/*" \) ! -name "cloz-*" ! -name pi -delete 2>/dev/null || true; done
# Symlink repo skills into the agent skill dirs (repo = single source of truth).
for dest in ~/.claude/skills ~/.agents/skills; do mkdir -p "$dest"
  for s in "$here"/skills/*/; do ln -sfn "${s%/}" "$dest/$(basename "$s")"; done; done
# Budget gates and quotas: without this file every spawn is queued. Created once, never overwritten (-L: not through a dangling link).
b=~/.config/cloz/budget.conf; [ -e "$b" ] || [ -L "$b" ] || { mkdir -p ~/.config/cloz; cp "$here/config/budget.conf" "$b"; }
# Third-party skills (config/skills.lock): only the missing ones, so an installed or edited copy is never overwritten.
fetch() { local i; for i in 1 2 3; do git -C "$1" fetch -q --depth 1 "https://github.com/$2" "$3" </dev/null && return; done; return 1; } # GitHub drops a connection now and then
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
while read -r repo sha path; do
  case "$repo" in ''|\#*) continue;; esac
  name=${path##*/}; dest=~/.agents/skills/$name; [ ! -e "$dest" ] || continue
  src=$tmp/$sha
  [ -d "$src" ] || { git init -q "$src"; need fetch "$src" "$repo" "$sha"; git -C "$src" checkout -q FETCH_HEAD; }
  # our grilling asks with a form (ask_user_question) instead of prose
  [ "$name" != grilling ] || git -C "$src" apply -p2 --directory="$path" "$here/config/grilling.patch"
  cp -r "$src/$path" "$tmp/$name"; mv "$tmp/$name" "$dest"
done < "$here/config/skills.lock"
# Commands: drop stale cloz-* links into this repo (removed/renamed scripts), then link every script except the lib.
mkdir -p ~/.local/bin; find ~/.local/bin/ -maxdepth 1 -type l -name 'cloz-*' \( -lname "*/cloz-crew/scripts/*" -o -lname "$here/scripts/*" \) -delete
for f in "$here"/scripts/*.sh; do n=$(basename "$f" .sh); [ "$n" = lib ] || ln -sfn "$f" ~/.local/bin/cloz-$n; done
# Merge disposable-cleanup allow rules into Claude Code settings (idempotent, keeps existing rules).
s=~/.claude/settings.json; [ -f "$s" ] || echo '{}' > "$s"
jq --slurpfile a "$here/config/claude-allow.json" '.permissions.allow=((.permissions.allow//[])+$a[0]|unique)' "$s" > "$s.tmp" && mv "$s.tmp" "$s"
# Merge allowed directories (config/claude-dirs.json + git repos in ~) so Claude Code does not prompt for them. ~ expands at install time.
"$here/scripts/claude-dirs.sh" "$s"
# Personal pi harness launcher: `clozpi` (own config dir ~/.pi/agent).
ln -sfn "$here/pi/bin/clozpi" ~/.local/bin/clozpi
# Dedicated pi runtime for clozpi (independent of gentle-shell's pinned pi).
need npm install --silent --prefix ~/.cloz-pi/runtime @earendil-works/pi-coding-agent@1.8.0
# First run of clozpi seeds ~/.pi/agent/settings.json from pi/config/settings.default.json; then install every package it lists
# (ponytail, bili, bg-tasks...). Extensions of this repo load from pi/ (package "pi" in that file).
"$here/pi/bin/clozpi" --print-env >/dev/null
for p in $(jq -r '.packages[]|select(startswith("/")|not)' ~/.pi/agent/settings.json); do
  PI_CODING_AGENT_DIR=~/.pi/agent need ~/.cloz-pi/runtime/node_modules/.bin/pi install "$p"
done
# Graph engine of cloz-finish (LangGraph): exact versions from the lock file, no third-party install scripts.
need npm ci --silent --omit=dev --ignore-scripts --prefix "$here/scripts/lib/graph"
# The same packages as one file, which cloz-finish loads faster.
need node "$here/scripts/lib/graph/bundle.mjs"
# Voice dictation (pi/voice, loaded by package "pi"): its native engine is not committed.
need npm ci --silent --omit=dev --prefix "$here/pi/voice"
# Herdr sidebar status (working/blocked/idle): herdr's own pi bridge.
command -v herdr >/dev/null && herdr integration install pi || true
# Vim prompt editor (third-party pi package), registered in clozpi's settings.json.
# Installed on disk only; pi/extensions/vim.ts loads it (a package would fight over the single editor slot).
# Its pi peers (any version) are provided by clozpi, so skip peer resolution for this one package only.
need npm install --silent --legacy-peer-deps --prefix ~/.pi/agent/npm @jadelclemens/pi-vim
# The local decision model (jevos) was removed: tell a machine that still has it. Never delete for the user.
old=${JEVOS_HOME:-$HOME/.local/share/jevos}; unit=$HOME/.config/systemd/user/jevos.service
if [ -d "$old" ] || [ -L "$unit" ] || [ -e "$unit" ]; then
  cat <<EOF
bootstrap: Cloz no longer uses the local model 'jevos'. To remove its service and downloaded files, run:
  systemctl --user stop jevos
  rm -f $unit ${unit%/*}/default.target.wants/jevos.service
  systemctl --user daemon-reload
  rm -rf "$old"
EOF
fi
