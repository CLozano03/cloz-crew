#!/usr/bin/env bash
# vendor-diff.sh [file]  -> compare the code copied from gentle-pi (lib/vendor/gentle-pi + ask-user-question) with upstream.
# Without arguments prints one row per file (identical / modified N lines / missing upstream). With a file, prints its diff.
# Upstream = GENTLE_PI_DIR, else the newest ~/.gentle-shell/versions/*/node_modules/gentle-pi.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
up="${GENTLE_PI_DIR:-$(ls -d "$HOME"/.gentle-shell/versions/*/node_modules/gentle-pi 2>/dev/null | sort -V | tail -1)}"
[ -d "$up/lib" ] || { echo "gentle-pi not found (set GENTLE_PI_DIR)" >&2; exit 1; }
# vendored file (relative to pi/) -> upstream file (relative to gentle-pi/)
pairs() {
  (cd "$here" && find lib/vendor/gentle-pi -name '*.ts' | sort) | while read -r f; do echo "$f lib/${f#lib/vendor/gentle-pi/}"; done
  echo "extensions/ask-user-question.ts extensions/ask-user-question.ts"
}
if [ $# -ge 1 ]; then
  while read -r mine theirs; do [ "$mine" = "$1" ] && exec diff -u "$up/$theirs" "$here/$mine"; done < <(pairs)
  echo "$1 is not a vendored file" >&2; exit 1
fi
echo "upstream: $up ($(jq -r .version "$up/package.json"))"
printf '%-58s %s\n' FILE STATUS
pairs | while read -r mine theirs; do
  if [ ! -f "$up/$theirs" ]; then s="missing upstream"
  else n=$(diff "$up/$theirs" "$here/$mine" | grep -c '^[<>]' || true); s=$([ "$n" = 0 ] && echo identical || echo "modified ($n lines)"); fi
  printf '%-58s %s\n' "$mine" "$s"
done
