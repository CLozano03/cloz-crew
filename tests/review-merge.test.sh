#!/usr/bin/env bash
# Review before merge (flow-gates/02): a DONE stays on its branch until the review of that exact commit says DONE. Real commands,
# temp repo and state, stubbed spawn, no herdr.
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
unset CLOZ_DIR CLOZ_ORCH_DIR CLOZ_AUTO_REVIEW CLOZ_AUTO_FIX HERDR_ENV
export CLOZ_HOME=$T/home CLOZ_JEVOS_CMD=/bin/true GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
printf '#!/usr/bin/env bash\necho "$*" >> "$SPAWNS"; exit ${STUB_RC:-0}\n' > "$T/stub"; chmod +x "$T/stub"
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

work 01-a
sha=$(git rev-parse cloz/f/01-a)
ok "DONE: not merged, worktree and branch kept" '! merged 01-a && [ -d "$p" ] && [ -n "$sha" ]'
ok "leftovers committed before the commit is recorded" '[ -z "$(git -C "$p" status --porcelain)" ] && git cat-file -e "$sha:01-a.txt"'
b=$CLOZ_DIR/briefs/01-a-review.md
ok "brief names branch, worktree, commit" 'grep -qx "Branch: cloz/f/01-a" "$b" && grep -qx "Worktree: $p" "$b" && grep -qx "Commit: $sha" "$b" && [ "$(n)" = 1 ]'
ok "status: in review, not done, dependent waits" '[ "$(st 01-a)" = REVIEW ] && [ "$(st 02-b)" = WAITING ]'
o=$("$S/status.sh" "$I"); d=$("$S/status.sh" "$I" --detail)
ok "summary, next step and detail" '[[ $o == *"0/2 listos"*"1 en revisión (01)"* && $o == *"Siguiente: esperar review de 01"* ]] && grep -Eq "^01-a +REVIEW" <<<"$d"'
ok "cleanup keeps it (gc, drop)" '"$S/wt.sh" gc >/dev/null; ! "$S/wt.sh" drop 01-a 2>/dev/null && [ -d "$p" ]'
echo more > "$p/late.txt"; rep 01-a-review DONE; fin 01-a-review
ok "moved branch: nothing merged, new review of the new commit" '! merged 01-a && [ "$(n)" = 2 ] && grep -qx "Commit: $(git rev-parse cloz/f/01-a)" "$b" && [ "$(st 01-a)" = REVIEW ]'
rep 01-a-review DONE; fin 01-a-review
ok "approval merges and drops the worktree" 'merged 01-a && merged late && [ ! -d "$p" ] && ! git rev-parse -q --verify cloz/f/01-a >/dev/null'
ok "then done, dependent ready" '[ "$(st 01-a)" = DONE ] && [ "$(st 02-b)" = READY ]'

for s in FAIL BLOCKED; do id=03-$s; tk $id; work $id; rep $id-review $s; : > "$SPAWNS"; fin $id-review
  ok "review $s: no merge, one decision, no fix, HELD" '! merged $id && [ -d "$p" ] && [ "$(asked $id)" = 1 ] && [ "$(n)" = 0 ] && [ "$(st $id)" = HELD ]'; done
"$S/wt.sh" merge 03-FAIL >/dev/null
"$S/decide.sh" answer "$(basename "$(grep -l '^from: 03-FAIL-review' "$CLOZ_HOME"/decisions/*.md)" .md)" accept >/dev/null
ok "accepted and merged by hand: done" '[ "$(st 03-FAIL)" = DONE ]'
tk 04-r; work 04-r; printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/04-r-review.md"; fin 04-r-review
ok "review rejected by the gates: one decision, no form" '! merged 04-r && [ "$(asked 04-r)" = 1 ] && ! grep -q "^NOTIFY" <<<"$out" && [ "$(st 04-r)" = HELD ]'
tk 05-d; work 05-d; mkdir -p "$CLOZ_DIR/panes"; echo p > "$CLOZ_DIR/panes/05-d-review"; touch -d '-5 min' "$CLOZ_DIR/panes/05-d-review"
printf '#!/bin/sh\nexit 1\n' > "$T/herdr"; chmod +x "$T/herdr"; PATH=$T:$PATH fin --dead 05-d-review
ok "dead review: no merge, one decision" '! merged 05-d && [ "$(asked 05-d)" = 1 ] && [ "$(st 05-d)" = HELD ]'
tk 06-n; STUB_RC=1 work 06-n
ok "review not launched: one decision" '! merged 06-n && [ "$(asked 06-n)" = 1 ] && [ "$(st 06-n)" = HELD ]'
tk 07-q; STUB_RC=4 work 07-q
ok "queued review just waits" '! merged 07-q && [ "$(asked 07-q)" = 0 ] && [ "$(st 07-q)" = REVIEW ]'
tk 08-c; work 08-c mine clash; p8=$p; tk 09-c; CLOZ_AUTO_REVIEW=0 work 09-c theirs clash
ok "auto review off merges at once" 'merged clash && [ ! -d "$p" ]'
rep 08-c-review DONE; fin 08-c-review
ok "conflict after approval: blocked, worktree kept" '[ -d "$p8" ] && [ "$(git show feat/f:clash.txt)" = theirs ] && grep -q "^STATUS: BLOCKED (policy: merge conflict" <<<"$out" && [ "$(st 08-c)" = BLOCKED ]'
"$S/queue.sh" add "$PWD" review code-review 07-q-review "$CLOZ_DIR/briefs/07-q-review.md" x >/dev/null
o=$("$S/queue.sh" drain 2>&1)
ok "a queued review passes the ticket gate when drained" 'grep -q "failed 07-q-review.*not inside herdr" <<<"$o"'
exit $fail
