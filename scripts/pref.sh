#!/usr/bin/env bash
# pref.sh "<preference> — <why>"  -> appends a dated line to $CLOZ_DIR/prefs.md (project state dir; survives session rotations)
set -euo pipefail
[ -n "${1:-}" ] || { echo "usage: pref.sh \"<preference> — <why>\"" >&2; exit 2; }
here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
. "$here/lib.sh"
printf '%s %s\n' "$(date +%F)" "$1" >> "$CLOZ_DIR/prefs.md"
