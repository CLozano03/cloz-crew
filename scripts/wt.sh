#!/usr/bin/env bash
# wt.sh new <feature> <id> | commit <id> | merge <id> [commit] | drop <id> [--force] | gc | list -> one git worktree + branch per worker, merged into ONE
# integration branch per feature. Deterministic, no LLM; never touches the main checkout.
#   feat/<feature>         integration branch, cut from $CLOZ_BASE_BRANCH, else develop, else origin/HEAD, else main/master, else current
#   cloz/<feature>/<id>    the worker's branch, cut from the tip of feat/<feature> (so it sees every merged blocker)
#   $CLOZ_DIR/wt/<id>      the worker's worktree (outside the repo);  $CLOZ_DIR/wt/_feat-<feature>  where merges happen
# Exit 8 = merge conflict (nothing merged, merge aborted). feat/<feature> -> base branch is a human decision (PR/tidy), not done here.
set -euo pipefail
. "$(dirname "$(readlink -f "$0")")/lib.sh"
W="$CLOZ_DIR/wt"; mkdir -p "$W"; cd "$root"
id_cfg=(); git config user.email >/dev/null 2>&1 || id_cfg=(-c user.name=cloz -c user.email=cloz@localhost)
base_branch() {
  [ -n "${CLOZ_BASE_BRANCH:-}" ] && { echo "$CLOZ_BASE_BRANCH"; return; }
  local b; for b in develop "$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null | sed 's|^origin/||')" main master; do
    [ -n "$b" ] && git show-ref --verify -q "refs/heads/$b" && { echo "$b"; return; }; done
  git rev-parse --abbrev-ref HEAD; }
load() { [ -f "$W/$1.env" ] || { echo "wt: no worktree for '$1'" >&2; exit 1; }; . "$W/$1.env"; } # sets feature branch path base
merged() { git merge-base --is-ancestor "$1" "$2"; }
in_review() { [ -f "$CLOZ_DIR/review/$1" ]; } # written by finish.sh: DONE but not approved yet
limit=${CLOZ_MERGE_TIMEOUT:-300} # seconds one git step of a merge may take; a waiter gives the turn twice that
# no detached `gc --auto`: it would keep the turn
bounded() { timeout -k 10 "$limit" git -c gc.auto=0 -c maintenance.auto=false "${id_cfg[@]}" "$@"; }
timed_out() { [ "$1" = 124 ] || [ "$1" = 137 ]; }
commit_left() { # id: work the worker left uncommitted still counts, so it is committed for it
  [ -n "$(git -C "$path" status --porcelain)" ] || return 0
  local rc=0; { bounded -C "$path" add -A && bounded -C "$path" commit -q -m "cloz: $1 (left uncommitted by the worker)"; } || rc=$?
  ! timed_out $rc || { echo "wt: committing the unsaved work of $1 did not finish within ${limit}s or was killed (a hung git hook or signing?); nothing merged"; exit 1; }
  return $rc; }
# one turn per feature for merges and drops, or a drop (or another merge) lands between a check and its merge.
# The lock is fd 9 and git inherits it, so it lasts while anything still merges. CLOZ_TURN: cloz-finish holds it and passed fd 9.
turn() {
  [ "${CLOZ_TURN:-}" != "$feature" ] || return 0
  mkdir -p "$CLOZ_DIR/locks"; exec 9>>"$CLOZ_DIR/locks/_feat-$feature"
  flock -w $((2 * limit)) 9 || { echo "wt: the merge turn of feat/$feature is still locked after $((2 * limit))s; nothing done"; exit 1; }
}
cmd=${1:-}; shift || true
case $cmd in
  new) feature=${1:?feature} id=${2:?id}
    if [ -f "$W/$id.env" ]; then . "$W/$id.env"; echo "$path"; exit 0; fi # retry of the same id: reuse
    fb=feat/$feature; branch=cloz/$feature/$id; path=$W/$id
    git show-ref --verify -q "refs/heads/$fb" || git branch "$fb" "$(base_branch)"
    from=$fb; if o=$(cat "$CLOZ_DIR/fixof/$id" 2>/dev/null) && git show-ref --verify -q "refs/heads/cloz/$feature/$o"; then from=cloz/$feature/$o; fi # fix of unmerged work
    if git show-ref --verify -q "refs/heads/$branch"; then git worktree add -q "$path" "$branch" >&2; else git worktree add -q -b "$branch" "$path" "$from" >&2; fi
    printf 'feature=%q\nbranch=%q\npath=%q\nbase=%q\n' "$feature" "$branch" "$path" "$(git rev-parse "$from")" > "$W/$id.env"
    "$(dirname "$(readlink -f "$0")")/emit.sh" git.branch_created id="$id" feature="$feature" branch="$branch" worktree="$path"
    echo "$path";;
  commit) id=${1:?id}; load "$id"; commit_left "$id" >&2; git rev-parse --verify "$branch";;
  merge) id=${1:?id}; load "$id"; turn; load "$id"; fb=feat/$feature; iw=$W/_feat-$feature # loaded again: dropped while waiting
    commit_left "$id"
    mkdir -p "$CLOZ_DIR/locks"; busy=$CLOZ_DIR/locks/_feat-$feature.merging
    # a mark left over = a merge died half way (MERGE_HEAD, index.lock, half a checkout): the merge worktree is made anew
    if [ -e "$busy" ]; then gd=$(git rev-parse --git-common-dir); rm -rf "$iw" "$gd/worktrees/_feat-$feature" "$gd/refs/heads/$fb.lock"; fi
    : > "$busy"
    rc=0; [ -d "$iw" ] || bounded worktree add -q "$iw" "$fb" >&2 || rc=$?
    if [ $rc != 0 ]; then
      ! timed_out $rc || { echo "wt: git worktree add of $fb did not finish within ${limit}s or was killed (a hung git hook?); not merged"; exit 1; }
      echo "wt: git worktree add of $fb failed (exit $rc); not merged"; exit 1; fi
    bounded -C "$iw" merge --no-ff -q -m "cloz: merge $id into $fb" "${2:-$branch}" >&2 || rc=$?
    if timed_out $rc; then
      echo "wt: merge of $branch into $fb did not finish within ${limit}s or was killed (a hung git hook or signing?); not merged"; exit 1; fi
    if [ $rc != 0 ]; then
      git -C "$iw" merge --abort >/dev/null 2>&1 || true; rm -f "$busy"; "$(dirname "$(readlink -f "$0")")/emit.sh" git.conflict id="$id" feature="$feature" branch="$branch" into="$fb"
      echo "merge conflict: $branch into $fb (worktree kept: $path)"; exit 8; fi
    rm -f "$busy"
    "$(dirname "$(readlink -f "$0")")/emit.sh" git.merge_completed id="$id" feature="$feature" branch="$branch" into="$fb"
    rm -f "$CLOZ_DIR/review/$id"
    echo "merged $branch into $fb";;
  drop) id=${1:?id}; force=${2:-}; load "$id"; turn
    [ -f "$W/$id.env" ] || { echo "wt: $id was merged or dropped while waiting; nothing discarded" >&2; exit 1; }
    load "$id"
    if in_review "$id" && [ "$force" != --force ]; then echo "wt: $branch is in review, not merged (use --force to discard)" >&2; exit 1; fi
    if ! merged "$branch" "feat/$feature" && [ "$force" != --force ]; then echo "wt: $branch has unmerged commits (use --force to discard)" >&2; exit 1; fi
    git worktree remove --force "$path" >/dev/null 2>&1 || rm -rf "$path"; git worktree prune
    git branch -D "$branch" >/dev/null 2>&1 || true
    if [ ! -f "$CLOZ_DIR/tickets/$id" ] && t=$(ticket_of "$id") && [ -n "$t" ]; then # keep the proof of a pre-tickets/ short id
      mkdir -p "$CLOZ_DIR/tickets"; echo "$t" > "$CLOZ_DIR/tickets/$id"; touch -r "$W/$id.env" "$CLOZ_DIR/tickets/$id"; fi
    rm -f "$W/$id.env" "$CLOZ_DIR/review/$id"; echo "dropped $id"
    # mark the ticket's thread closed
    if [ -f "$CLOZ_DIR/langgraph.db" ] && [ "${CLOZ_IN_GRAPH:-}" != "$id" ]; then
      "$(dirname "$(readlink -f "$0")")/finish.sh" --closed "$id" "$feature" || echo "wt: $id dropped, its graph thread is not marked closed" >&2
    fi;;
  gc) # finished workers whose work is merged, then feature branches fully merged into the base branch with no live worker
    for f in "$W"/*.env; do [ -f "$f" ] || continue; i=$(basename "$f" .env); load "$i"
      [ -f "$CLOZ_DIR/done/$i" ] && ! in_review "$i" && merged "$branch" "feat/$feature" && "$0" drop "$i"; done
    bb=$(base_branch)
    for fb in $(git for-each-ref --format='%(refname:short)' 'refs/heads/feat/*'); do f=${fb#feat/}
      grep -ql "^feature=$f\$" "$W"/*.env 2>/dev/null && continue
      merged "$fb" "$bb" || continue
      git worktree remove --force "$W/_feat-$f" >/dev/null 2>&1 || true; git branch -d "$fb" >/dev/null && echo "removed $fb (merged into $bb)"; done
    git worktree prune;;
  list) for f in "$W"/*.env; do [ -f "$f" ] || continue; load "$(basename "$f" .env)"; echo "$(basename "$f" .env) $branch $path"; done;;
  *) echo "usage: cloz-wt new <feature> <id> | commit <id> | merge <id> [commit] | drop <id> [--force] | gc | list" >&2; exit 2;;
esac
