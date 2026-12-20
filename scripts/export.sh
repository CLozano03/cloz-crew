#!/usr/bin/env bash
# cloz-export [out.tar]: tar of $CLOZ_HOME + own profiles + clozpi settings + manifest.json. No credentials (jira-config.yml, auth*).
set -euo pipefail
here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
H="${CLOZ_HOME:-$HOME/.local/state/cloz}"; P="${CLOZ_PROFILES_DIR:-$HOME/.config/cloz/profiles}"; PI="${CLOZ_PI_DIR:-$HOME/.cloz-pi/agent}"
out=$(realpath -m "${1:-cloz-export-$(date +%Y%m%d).tar}")
st=$(mktemp -d); trap 'rm -rf "$st"' EXIT; mkdir -p "$st/cloz_home" "$st/profiles" "$st/clozpi"
cp_(){ [ -d "$1" ] && tar -C "$1" --exclude='jira-config.yml' --exclude='auth*' -cf - . | tar -C "$2" -xf -; return 0; }
cp_ "$H" "$st/cloz_home"; cp_ "$P" "$st/profiles"
[ -f "$PI/settings.json" ] && cp "$PI/settings.json" "$st/clozpi/"
repo=$(git rev-parse --show-toplevel 2>/dev/null || true)
jq -n --arg d "$(date -u +%FT%TZ)" --arg a "$here" --arg b "$repo" '{version:1,date:$d,repos:([$a,$b]|map(select(.!=""))|unique)}' > "$st/manifest.json"
tar -C "$st" -cf "$out" .
echo "exported: $out"
echo "Reconfigure on the new machine (not exported):"
echo "  - Jira: run 'jira init' (token / ~/.config/.jira/.config.yml, per-session jira-config.yml)"
echo "  - claude auth: run 'claude' and log in; clozpi auth (~/.cloz-pi/agent/auth.json)"
