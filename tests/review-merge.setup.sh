# Shared setup of tests/review-merge-*.test.sh (sourced, not a test).
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
unset CLOZ_DIR CLOZ_ORCH_DIR CLOZ_AUTO_REVIEW CLOZ_AUTO_FIX HERDR_ENV
export CLOZ_HOME=$T/home GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
# Like spawn.sh, a launched worker leaves a pane record; the fake herdr keeps the real one out of the test.
printf '#!/usr/bin/env bash\necho "$*" >> "$SPAWNS"; [ "${STUB_RC:-0}" != 0 ] || { d=${4%%/briefs/*}; mkdir -p "$d/panes"; echo p > "$d/panes/$3"; }; exit ${STUB_RC:-0}\n' > "$T/stub"; chmod +x "$T/stub"
mkdir "$T/bin"; printf '#!/bin/sh\nexit 1\n' > "$T/bin/herdr"; chmod +x "$T/bin/herdr"; export PATH=$T/bin:$PATH
export CLOZ_SPAWN_CMD=$T/stub SPAWNS=$T/spawns; : > "$SPAWNS"
cd "$T" && git init -q -b develop repo && cd repo && echo base > a.txt && git add a.txt && git commit -qm init; . "$S/lib.sh"
I=$PWD/.scratch/f/issues; mkdir -p "$I"
tk() { printf '# %s\n**Blocked by:** %s\n- [ ] x\n' "$1" "${2:-None}" > "$I/$1.md"; }
tk 01-a; tk 02-b 01
rep() { sleep 0.01; printf 'STATUS: %s\nCHECKS: ok\n' "$2" > "$CLOZ_DIR/inbox/$1.md"; rm -f "$CLOZ_DIR/done/$1"; }
fin() { out=$("$S/finish.sh" "$@" 2>&1); }
work() { p=$("$S/wt.sh" new f "$1"); echo "${2:-$1}" > "$p/${3:-$1}.txt"; rep "$1" DONE; fin "$1"; }
st() { "$S/status.sh" "$I" --json | jq -r ".tickets[]|select(.ticket==\"$1\").state"; }
merged() { git cat-file -e "feat/f:$1.txt" 2>/dev/null; }
asked() { grep -l "^from: $1-review" "$CLOZ_HOME"/decisions/*.md 2>/dev/null | wc -l; }
n() { wc -l < "$SPAWNS"; }
# The second feature, g (fix or accept a failed review): approved, so its tickets can get a fix.
feature_g() {
mkdir -p "$I/.." "$CLOZ_DIR/meta" "$CLOZ_DIR/tickets"; : > "$I/../spec.md"; printf 'spec\ntickets\n' > "$I/../.approved"
fixable() { echo '{"profile":"implement","skill":"cloz-implement"}' > "$CLOZ_DIR/meta/$1.json"; }
F=$PWD/.scratch/g/issues; mkdir -p "$F"; : > "$F/../spec.md"; printf 'spec\ntickets\n' > "$F/../.approved"; I0=$I; I=$F
gwork() { p=$("$S/wt.sh" new g "$1"); echo "$1" > "$p/$1.txt"; rep "$1" DONE; fin "$1"; }
in_g() { git cat-file -e "feat/g:$1.txt" 2>/dev/null; }
dec() { basename "$(grep -l "^from: $1-review" "$CLOZ_HOME"/decisions/*.md | head -1)" .md; }
ans() { out=$("$S/decide.sh" answer "$(dec "$1")" "$2" 2>&1); }
}
