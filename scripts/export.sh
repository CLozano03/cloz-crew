#!/usr/bin/env bash
# cloz-export [out.tar]: tar of $CLOZ_HOME + own profiles + clozpi settings + manifest.json. No credentials (jira-config.yml, auth*).
set -euo pipefail
here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
H="${CLOZ_HOME:-$HOME/.local/state/cloz}"; P="${CLOZ_PROFILES_DIR:-$HOME/.config/cloz/profiles}"; PI="${CLOZ_PI_DIR:-$HOME/.pi/agent}"
out=$(realpath -m "${1:-cloz-export-$(date +%Y%m%d).tar}")
st=$(mktemp -d); trap 'rm -rf "$st"' EXIT; mkdir -p "$st/cloz_home" "$st/profiles" "$st/clozpi"
cp_(){ [ -d "$1" ] && tar -C "$1" --exclude='jira-config.yml' --exclude='auth*' -cf - . | tar -C "$2" -xf -; return 0; }
cp_ "$H" "$st/cloz_home"; cp_ "$P" "$st/profiles"
[ -f "$PI/settings.json" ] && cp "$PI/settings.json" "$st/clozpi/"
repo=$(git rev-parse --show-toplevel 2>/dev/null || true)
# memory is keyed by the main checkout: list it too, so import can rename it when exporting from a worktree
main=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true); main=${main%/.git}
jq -n --arg d "$(date -u +%FT%TZ)" --arg a "$here" --arg b "$repo" --arg c "$main" '{version:1,date:$d,repos:([$a,$b,$c]|map(select(.!=""))|unique)}' > "$st/manifest.json"
tar -C "$st" -cf "$out" .
echo "exported: $out"
echo "Reconfigure on the new machine (not exported):"
echo "  - Jira: run 'jira init' (token / ~/.config/.jira/.config.yml, per-session jira-config.yml)"
echo "  - claude auth: run 'claude' and log in; clozpi auth (~/.pi/agent/auth.json)"
