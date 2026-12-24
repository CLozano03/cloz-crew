#!/usr/bin/env bash
# Compares the shell finish.sh of a base commit with the working tree's on the same cases: output, exit codes, state files
# (decisions, events, usage rows), ticket files and branches. Not in tests/run.sh: it is a migration check against history.
# Run: tests/finish-compare.sh [base-ref]   (CASES="case_accept ..." runs only those)
set -uo pipefail
. "$(dirname "$0")/env.sh"
unset HERDR_ENV HERDR_PANE_ID HERDR_AGENT_NAME
repo=$(cd "$(dirname "$0")/.." && pwd); base=${1:-80e2358}; W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
mkdir "$W/old" "$W/new"
git -C "$repo" archive "$base" scripts rules profiles | tar -x -C "$W/old"
cp -r "$repo"/{scripts,rules,profiles} "$W/new/"
export HOME=$W/run CLOZ_HOME=$W/run/home CLOZ_JEVOS_CMD=/bin/true CLOZ_USAGE_LOG=$W/run/usage.jsonl CLOZ_FOCUS_GRACE=0
export PI_CODING_AGENT_DIR=$W/run/pi # never the live sessions and usage.json
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t GIT_AUTHOR_DATE='2026-01-01T00:00:00Z' GIT_COMMITTER_DATE='2026-01-01T00:00:00Z'

setup() {
  mkdir -p "$W/run/bin"
  printf '#!/bin/sh\nexit 1\n' > "$W/run/bin/herdr"
  printf '#!/usr/bin/env bash\necho "$*" >> "$SPAWNS"; [ "${STUB_RC:-0}" != 0 ] || { d=${4%%/briefs/*}; case $4 in */briefs/*) mkdir -p "$d/panes"; echo p > "$d/panes/$3";; esac; }; exit ${STUB_RC:-0}\n' > "$W/run/stub"
  chmod +x "$W/run/bin/herdr" "$W/run/stub"
  export PATH=$W/run/bin:$PATH CLOZ_SPAWN_CMD=$W/run/stub SPAWNS=$W/run/spawns; : > "$SPAWNS"
  git init -q -b develop "$W/run/repo" && cd "$W/run/repo" && echo base > a.txt && git add a.txt && git commit -qm init
  . "$S/lib.sh"
  I=$PWD/.scratch/f/issues; mkdir -p "$I" "$CLOZ_DIR/meta"; : > "$I/../spec.md"; printf 'spec\ntickets\n' > "$I/../.approved"
}
tk() { printf '# %s\nScope: src/\n**Blocked by:** None\n- [ ] x\n' "$1" > "$I/$1.md"
  echo "{\"id\":\"$1\",\"profile\":\"implement\",\"skill\":\"cloz-implement\",\"kind\":\"pi\",\"started\":1,\"start\":{\"p5h\":1}}" > "$CLOZ_DIR/meta/$1.json"; }
rep() { sleep 0.01; printf 'STATUS: %s\n%s\n' "$2" "${3-CHECKS: ok}" > "$CLOZ_DIR/inbox/$1.md"; rm -f "$CLOZ_DIR/done/$1"; }
fin() { echo "\$ finish $*"; "$S/finish.sh" "$@" 2>&1; echo "rc=$?"; }
work() { tk "$1"; p=$("$S/wt.sh" new f "$1" 2>/dev/null); echo "${2:-$1}" > "$p/${3:-$1}.txt"; rep "$1" DONE; fin "$1"; }
review() { rep "$1-review" "${2:-DONE}"; fin "$1-review"; }
answer() { echo "\$ answer $2"; "$S/decide.sh" answer "$(basename "$(grep -l "^from: $1-review" "$CLOZ_HOME"/decisions/*.md | head -1)" .md)" "$2" 2>&1; echo "rc=$?"; }
clash() { (cd "$CLOZ_DIR/wt/_feat-f" && echo theirs > "$1.txt" && git add . && git commit -qm clash); }

case_done() { tk 01-a; rep 01-a DONE; fin 01-a; fin 01-a; fin nope; }
case_done_review_launched() { work 01-a; fin 01-a; }
case_fail() { tk 01-a; rep 01-a FAIL 'NOTES: bug'; fin 01-a; }
case_blocked() { work 01-a; rep 01-a BLOCKED 'NOTES: stuck'; fin 01-a; review 01-a; }
case_rejected_report() { work 01-a; rep 01-a DONE 'NOTES: trust me'; fin 01-a; printf 'CHANGED: x' > "$CLOZ_DIR/inbox/g.md"; fin g; review 01-a; }
case_policy_block() { tk 01-a; p=$("$S/wt.sh" new f 01-a 2>/dev/null); printf 'AKIA%s\n' ABCDEFGHIJKLMNOP > "$p/key.txt"; rep 01-a DONE; fin 01-a; }
case_merge_conflict() { work 01-a mine clash; "$S/wt.sh" new f 02-b >/dev/null 2>&1; CLOZ_AUTO_REVIEW=0 work 02-b theirs clash; review 01-a
  tk 03-c; p=$("$S/wt.sh" new f 03-c 2>/dev/null); echo mine > "$p/c.txt"; clash c; rep 03-c DONE; CLOZ_AUTO_REVIEW=0 fin 03-c; }
case_dead_worker() { fin --dead x1; fin --dead old.ready; work 01-a; touch -d '-5 min' "$CLOZ_DIR/panes/01-a-review"; fin --dead 01-a-review
  work 02-b; echo v2 > "$p/v2.txt"; rep 02-b DONE; fin 02-b; touch -d '-5 min' "$CLOZ_DIR/panes/02-b-review"; fin --dead 02-b-review; }
case_approved() { work 01-a; review 01-a; fin 01-a-review; }
case_moved() { work 01-a; echo late > "$p/late.txt"; review 01-a; review 01-a; }
case_failed_review() { work 01-a; review 01-a FAIL; fin 01-a-review; }
case_fix_of_fix() { work 01-a; review 01-a FAIL; work 02-fix-a; review 02-fix-a FAIL; answer 02-fix-a accept; }
case_fix_approved() { work 01-a; review 01-a FAIL; work 02-fix-a; review 02-fix-a; }
case_fix_refused() { work 01-a; STUB_RC=1 review 01-a FAIL; }
case_blocked_review() { work 01-a; review 01-a BLOCKED; answer 01-a drop; }
case_accept() { work 01-a; CLOZ_AUTO_FIX=0 review 01-a FAIL; answer 01-a accept; }
case_accept_newer() { work 01-a; CLOZ_AUTO_FIX=0 review 01-a FAIL; echo n > "$p/n.txt"; rep 01-a DONE; fin 01-a; answer 01-a accept; }
case_no_launch() { STUB_RC=1 work 01-a; STUB_RC=4 work 02-b; fin --nolaunch 02-b-review 7; fin --nofix none why; }
case_orphans() { STUB_RC=4 work 01-a; fin --orphans; fin --orphan 01-a; }

snapshot() {
  echo "--- spawns"; cat "$SPAWNS"
  echo "--- state"; (cd "$W/run" && find home repo/.scratch usage.jsonl -type f ! -path 'home/*/wt/*' ! -name '*.lock' 2>/dev/null | LC_ALL=C sort |
    while read -r f; do echo "== $f"; cat "$f"; echo; done)
  echo "--- worktrees"; ls "$CLOZ_DIR/wt" 2>/dev/null
  echo "--- branches"; git -C "$W/run/repo" for-each-ref --format='%(refname:short)' | while read -r b; do echo "== $b"; git -C "$W/run/repo" log --format='%s %T' "$b"; done
}
# what differs between two runs of the same code: clocks, random decision ids
normal() { sed -E 's/[0-9]{8}-[0-9]{6}-([A-Za-z0-9._-]+)-[0-9]+/ID-\1/g; s/[0-9]{4}-[0-9]{2}-[0-9]{2}(T| )?[0-9:]{8}(\.[0-9]+)?([+-][0-9:]+|Z)?/DATE/g; s/\b1[0-9]{18}\b/NS/g; s/\b1[0-9]{9}\b/T/g; s/"(secs|age_s)":-?[0-9]+/"\1":N/g; s/\b[0-2][0-9]:[0-5][0-9] /HM /g'; }

fail=0
for c in ${CASES:-$(declare -F | awk '$3 ~ /^case_/ {print $3}')}; do
  for side in old new; do
    S=$W/run/cloz/scripts; rm -rf "$W/run"; mkdir -p "$W/run"; cp -r "$W/$side" "$W/run/cloz"
    (setup; "$c"; snapshot) 2>&1 | normal > "$W/$c.$side"
  done
  if diff "$W/$c.old" "$W/$c.new" > "$W/diff"; then echo "ok   ${c#case_} ($(wc -l < "$W/$c.new") lines equal)"
  else echo "FAIL ${c#case_}"; head -30 "$W/diff"; fail=1; fi
done
exit $fail
