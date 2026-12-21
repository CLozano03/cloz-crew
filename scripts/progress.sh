#!/usr/bin/env bash
# progress.sh <task-id> EMPIEZO|SIGO|ESPERO|TERMINADA "<one line>" -> appends a dated line to $CLOZ_DIR/log/<task-id>.log (append-only).
# Workers call it (cloz-progress); cloz-status and cloz-panel show the last line per ticket. A view aid, never the source of truth.
set -euo pipefail
[ $# -ge 3 ] || { echo "usage: cloz-progress <task-id> EMPIEZO|SIGO|ESPERO|TERMINADA \"<line>\"" >&2; exit 2; }
id=$1 st=$2; shift 2
case $st in EMPIEZO|SIGO|ESPERO|TERMINADA) ;; *) echo "state must be EMPIEZO|SIGO|ESPERO|TERMINADA" >&2; exit 2;; esac
[ -n "${CLOZ_DIR:-}" ] || . "$(dirname "$(readlink -f "$0")")/lib.sh"
mkdir -p "$CLOZ_DIR/log"; printf '%s %s %s\n' "$(date +%H:%M)" "$st" "$*" >> "$CLOZ_DIR/log/$id.log"
"$(dirname "$(readlink -f "$0")")/emit.sh" worker.progress id="$id" state="$st" line="$*"
