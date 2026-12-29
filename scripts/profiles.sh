#!/usr/bin/env bash
# profiles.sh list | show <name> | new <name> [from] | resolve <name>
# Profiles: <repo>/profiles/*.conf (defaults) overridden by ${CLOZ_PROFILES_DIR:-~/.config/cloz/profiles}/*.conf (yours win).
# Always loaded (indispensable, whatever EXTENSIONS says): worker-mailbox.ts (steering/cloz-send), truncate-bash.ts, guard.ts. See docs/STEERING.md.
# Keys: DESCRIPTION KIND(pi|claude) MODEL TOOLS(csv) MCP(0|1) EXTENSIONS(0|1|list of extension files: bare name = pi/extensions/<name>, else path) PACKAGES(space-separated pi package sources, -e each) CONTEXT(0|1) SKILLS(space-separated names) DENY(csv of push,merge,send: the guard blocks those commands) AUTO_REVIEW(1 default; 0 = a DONE of this profile launches no review worker) REVIEW("<profile> <skill>" that reviews its work; default "review code-review")
set -euo pipefail
here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
user="${CLOZ_PROFILES_DIR:-$HOME/.config/cloz/profiles}"
find_profile() { # prints path, user dir first
  for d in "$user" "$here/profiles"; do [ -f "$d/$1.conf" ] && { echo "$d/$1.conf"; return 0; }; done; return 1; }
names() { { ls "$user" 2>/dev/null; ls "$here/profiles" 2>/dev/null; } | grep '\.conf$' | sed 's/\.conf$//' | sort -u; }
load() { # load <name> in current shell with defaults
  DESCRIPTION="" KIND=pi MODEL="" TOOLS="" MCP=1 EXTENSIONS=1 CONTEXT=1 SKILLS="" DENY="" EXTRA_EXT="" PACKAGES="" AUTO_REVIEW=1 REVIEW="review code-review"
  # shellcheck disable=SC1090
  . "$(find_profile "$1")"
  local d; for d in ${DENY//,/ }; do case $d in push|merge|send) ;; *) echo "profile $1: unknown DENY '$d' (allowed: push,merge,send)" >&2; return 1;; esac; done; }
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
    n=${1:?name}; find_profile "$n" >/dev/null || exit 2; load "$n" || exit 3; a=""
    [ -n "$MODEL" ] && a="$a --model $MODEL"
    [ -n "$TOOLS" ] && a="$a --tools $TOOLS"
    if [ "$KIND" = pi ]; then
      [ "$MCP" = 0 ] && a="$a --no-mcp"; r=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/pi/extensions
      [ "$EXTENSIONS" = 1 ] || a="$a -ne" # 1 = load everything pi finds; 0 or a list = only what is named here
      # -ne also drops /accounts: without it a worker ignores the default account and bills pi's built-in login.
      acc="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}/npm/node_modules/@narumitw/pi-accounts/dist/index.ts"
      [ "$EXTENSIONS" = 1 ] || [ ! -f "$acc" ] || a="$a -e $acc"
      a="$a -e $r/worker-mailbox.ts -e $r/truncate-bash.ts -e $r/guard.ts"
      for e in $EXTENSIONS; do case $e in 0|1|guard.ts|"$r/guard.ts") ;; */*) a="$a -e $e";; *) a="$a -e $r/$e";; esac; done
      for e in $EXTRA_EXT $PACKAGES; do a="$a -e $e"; done
      [ "$CONTEXT" = 0 ] && a="$a -nc"
    else
      [ "$MCP" = 0 ] && a="$a --strict-mcp-config"
    fi
    printf 'p_kind=%q p_args=%q p_skills=%q p_tools=%q p_deny=%q p_review=%q p_auto_review=%q\n' "$KIND" "$a" "$SKILLS" "$TOOLS" "$DENY" "$REVIEW" "$AUTO_REVIEW" ;;
  *) echo "usage: cloz-profiles list|show <n>|new <n> [from]|resolve <n>" >&2; exit 1 ;;
esac
