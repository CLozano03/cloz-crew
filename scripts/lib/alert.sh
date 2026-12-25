#!/usr/bin/env bash
# alert.sh <title> <body>: optional phone (CLOZ_PUSH_URL, ntfy-style) or desktop (CLOZ_PUSH_DESKTOP=1) alert, off by default.
# Callers pass only a title and a generic body, never ticket/report/decision text. Silent, bounded to a few seconds, always exit 0.
t=$(printf %s "${1:-}" | tr '\000-\037\177' ' ') # no new header lines
[[ $t != -* ]] || t=" $t" # not an option
if [ -n "${CLOZ_PUSH_URL:-}" ]; then timeout -k 1 3 curl -fsS --data-raw "${2:-}" -H "Title: $t" -- "$CLOZ_PUSH_URL"
elif [ "${CLOZ_PUSH_DESKTOP:-}" = 1 ]; then timeout -k 1 3 herdr notification show --body "${2:-}" "$t"
fi </dev/null >/dev/null 2>&1
exit 0
