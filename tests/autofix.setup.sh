# Shared setup of tests/autofix*.test.sh (sourced, not a test).
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HOME=$T CLOZ_HOME=$T/home; unset CLOZ_ORCH_DIR CLOZ_AUTO_FIX CLOZ_ANY_TICKET; mkdir -p "$CLOZ_HOME"; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cd "$T" && git init -q repo && cd repo; . "$S/lib.sh"
printf '#!/usr/bin/env bash\necho "$*" >> "$SPAWNS"; sleep "${STUB_SLEEP:-0}"; exit ${STUB_RC:-0}\n' > "$T/spawn-stub"; chmod +x "$T/spawn-stub"
export CLOZ_SPAWN_CMD=$T/spawn-stub SPAWNS=$T/spawns; mkdir -p "$CLOZ_DIR/meta"
feature() { # name -> approved feature with ticket 01-<name>, its worker's meta
  d=$T/repo/.scratch/$1/issues; mkdir -p "$d"; : > "$d/../spec.md"; printf 'spec\ntickets\n' > "$d/../.approved"
  printf '# 01\nScope: src/\nBlocked by: None\n- [ ] x\n' > "$d/01-$1.md"
  echo '{"profile":"implement","skill":"cloz-implement"}' > "$CLOZ_DIR/meta/01-$1.json"; : > "$SPAWNS"; }
review() { # id status -> report + finish; output in $out
  printf 'STATUS: %s\nNOTES: bug\n' "$2" > "$CLOZ_DIR/inbox/$1-review.md"; out=$("$S/finish.sh" "$1-review" 2>&1); }
asked() { grep -rqs "Review of $1 " "$CLOZ_HOME/decisions"; }
n() { wc -l < "$SPAWNS"; }

