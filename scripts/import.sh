#!/usr/bin/env bash
# cloz-import <export.tar> [old=new ...]: restore an export; project dirs <repo>-<cksum path> are renamed for the mapped new path.
set -euo pipefail
here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)
tarf=${1:?usage: cloz-import <export.tar> [old=new ...]}; shift
H="${CLOZ_HOME:-$HOME/.local/state/cloz}"; P="${CLOZ_PROFILES_DIR:-$HOME/.config/cloz/profiles}"; PI="${CLOZ_PI_DIR:-$HOME/.pi/agent}"
st=$(mktemp -d); trap 'rm -rf "$st"' EXIT; tar -C "$st" -xf "$tarf"
v=$(jq -r .version "$st/manifest.json")
[ "$v" = 1 ] || { echo "cloz-import: unsupported manifest version '$v' (expected 1)" >&2; exit 1; }
h(){ printf %s "$1" | cksum | cut -d' ' -f1; }
declare -A map; for m in "$@"; do map[${m%%=*}]=${m#*=}; done
while IFS= read -r r; do
  d="$st/cloz_home/$(basename "$r")-$(h "$r")"; [ -d "$d" ] || continue
  if [ -n "${map[$r]:-}" ]; then n=${map[$r]}; mv "$d" "$st/cloz_home/$(basename "$n")-$(h "$n")"
  else echo "warning: no mapping for project $r (kept under its old name)"; fi
done < <(jq -r '.repos[]' "$st/manifest.json")
mkdir -p "$H" "$P" "$PI"
# clozpi's settings name this repo's pi/ package by absolute path: point it at this checkout
s=$st/clozpi/settings.json
[ ! -f "$s" ] || { jq --slurpfile m "$st/manifest.json" --arg pi "$here/pi" 'if .packages then .packages |= map(if IN($m[0].repos[] + "/pi") then $pi else . end) else . end' "$s" > "$s.new" && mv "$s.new" "$s"; }
cp -a "$st/cloz_home/." "$H/"; cp -a "$st/profiles/." "$P/"; cp -a "$st/clozpi/." "$PI/"
echo "imported into $H"
echo "next: run $here/bootstrap.sh (installs the packages those settings name)"
