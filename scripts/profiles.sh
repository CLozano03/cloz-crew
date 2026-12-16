#!/usr/bin/env bash
# profiles.sh list | show <name> | new <name> [from] | resolve <name>
# Profiles: <repo>/profiles/*.conf (defaults) overridden by ${CLOZ_PROFILES_DIR:-~/.config/cloz/profiles}/*.conf (yours win).
# Keys: DESCRIPTION KIND(pi|claude) MODEL TOOLS(csv) MCP(0|1) EXTENSIONS(0|1) CONTEXT(0|1) SKILLS(space-separated names)
set -euo pipefail
here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
user="${CLOZ_PROFILES_DIR:-$HOME/.config/cloz/profiles}"
find_profile() { # prints path, user dir first
  for d in "$user" "$here/profiles"; do [ -f "$d/$1.conf" ] && { echo "$d/$1.conf"; return 0; }; done; return 1; }
names() { { ls "$user" 2>/dev/null; ls "$here/profiles" 2>/dev/null; } | grep '\.conf$' | sed 's/\.conf$//' | sort -u; }
load() { # load <name> in current shell with defaults
  DESCRIPTION="" KIND=pi MODEL="" TOOLS="" MCP=1 EXTENSIONS=1 CONTEXT=1 SKILLS=""
  # shellcheck disable=SC1090
  . "$(find_profile "$1")"; }
cmd=${1:-list}; shift || true
case "$cmd" in
  list)
    printf '%-12s %-7s %-6s %-22s %-22s %s\n' PROFILE SOURCE KIND MODEL SKILLS DESCRIPTION
    for n in $(names); do p=$(find_profile "$n"); src=repo; [ "${p%/*}" = "$user" ] && src=user
      ( load "$n"; printf '%-12s %-7s %-6s %-22s %-22s %s\n' "$n" "$src" "$KIND" "${MODEL:-default}" "${SKILLS:--}" "$DESCRIPTION" ); done
    echo "(yours: $user — same name overrides; create with: cloz-profiles new <name> [from])" ;;
  show) p=$(find_profile "${1:?name}") || { echo "unknown profile $1" >&2; exit 1; }; echo "# $p"; cat "$p" ;;
  new) n=${1:?name}; from=${2:-implement}; mkdir -p "$user"; [ -e "$user/$n.conf" ] && { echo "$user/$n.conf exists" >&2; exit 1; }
    cp "$(find_profile "$from")" "$user/$n.conf"; echo "created $user/$n.conf (edit it)" ;;
  resolve) # eval-able: p_kind p_args p_skills
    n=${1:?name}; find_profile "$n" >/dev/null || exit 2; load "$n"; a=""
    [ -n "$MODEL" ] && a="$a --model $MODEL"
    [ -n "$TOOLS" ] && a="$a --tools $TOOLS"
    if [ "$KIND" = pi ]; then
      [ "$MCP" = 0 ] && a="$a --no-mcp"; [ "$EXTENSIONS" = 0 ] && a="$a -ne"; r=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/pi/extensions; a="$a -e $r/worker-mailbox.ts -e $r/truncate-bash.ts"; o="${PI_CODING_AGENT_DIR:-$HOME/.cloz-pi/agent}/npm/node_modules/@damngamerz/pi-otel/dist/index.js"; [ "$EXTENSIONS" = 0 ] && [ -f "$o" ] && a="$a -e $o"; [ "$CONTEXT" = 0 ] && a="$a -nc"  # pi-otel loads even with -ne, for Grafana
    else
      [ "$MCP" = 0 ] && a="$a --strict-mcp-config"
    fi
    printf 'p_kind=%q p_args=%q p_skills=%q\n' "$KIND" "$a" "$SKILLS" ;;
  *) echo "usage: cloz-profiles list|show <n>|new <n> [from]|resolve <n>" >&2; exit 1 ;;
esac
