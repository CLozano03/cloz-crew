#!/usr/bin/env bash
# Tests for wt.sh: worktree per worker, merge into feat/<feature>, conflicts, cleanup. Isolated CLOZ_HOME, temp repo.
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cd "$T" && git init -q -b develop repo && cd repo && echo base > a.txt && git add . && git commit -qm init; . "$S/lib.sh"
p=$("$S/wt.sh" new f1 w1)
ok "worktree created on its own branch from feat/f1" '[ -d "$p" ] && [ "$(git -C "$p" branch --show-current)" = cloz/f1/w1 ] && git rev-parse -q --verify feat/f1 >/dev/null'
ok "new again with the same id reuses it" '[ "$("$S/wt.sh" new f1 w1)" = "$p" ]'
echo work > "$p/b.txt"   # left UNCOMMITTED on purpose
ok "merge commits leftovers and merges into feat/f1" '"$S/wt.sh" merge w1 >/dev/null && git show feat/f1:b.txt | grep -q work'
ok "main checkout and develop untouched" '[ ! -e b.txt ] && ! git show develop:b.txt 2>/dev/null'
p2=$("$S/wt.sh" new f1 w2)
ok "second worker starts from the merged tip (sees w1 work)" '[ -f "$p2/b.txt" ]'
ok "drop removes worktree and branch of a merged worker" '"$S/wt.sh" drop w1 >/dev/null && [ ! -d "$p" ] && ! git rev-parse -q --verify cloz/f1/w1 >/dev/null'
echo two > "$p2/b.txt"; git -C "$p2" commit -qam w2
p3=$("$S/wt.sh" new f1 w3); echo three > "$p3/b.txt"; git -C "$p3" commit -qam w3 2>/dev/null || { git -C "$p3" add -A; git -C "$p3" commit -qm w3; }
"$S/wt.sh" merge w2 >/dev/null; "$S/wt.sh" merge w3 >/dev/null; rc=$?
ok "conflicting merge exits 8 and leaves feat/f1 clean" '[ $rc = 8 ] && [ -z "$(git -C "$T/home"/*/wt/_feat-f1 status --porcelain)" ] && git show feat/f1:b.txt | grep -q two'
ok "drop of an unmerged worker refuses without --force" '! "$S/wt.sh" drop w3 2>/dev/null && [ -d "$p3" ]'
ok "drop --force discards it" '"$S/wt.sh" drop w3 --force >/dev/null && [ ! -d "$p3" ]'
mkdir -p "$CLOZ_DIR/done"; touch "$CLOZ_DIR/done/w2"; echo unsaved > "$p2/u.txt"
ok "drop refuses a merged worker with uncommitted work" '! "$S/wt.sh" drop w2 2>/dev/null && [ -f "$p2/u.txt" ]'
ok "gc keeps it and does not fail" '"$S/wt.sh" gc >/dev/null 2>&1 && [ -f "$p2/u.txt" ]'
rm "$p2/u.txt"; "$S/wt.sh" gc >/dev/null
ok "gc removes finished+merged worker" '[ ! -d "$p2" ] && ! git rev-parse -q --verify cloz/f1/w2 >/dev/null'
ok "gc keeps feat/f1 while it is not merged into develop" 'git rev-parse -q --verify feat/f1 >/dev/null'
git merge -q --no-ff feat/f1 -m ship; "$S/wt.sh" gc >/dev/null
ok "gc removes feat/f1 once merged into develop" '! git rev-parse -q --verify feat/f1 >/dev/null'
[ $fail = 0 ]
