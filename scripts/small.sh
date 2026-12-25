#!/usr/bin/env bash
# small.sh start "<task>" | done | check <path> (new content on stdin): the inline path for a small task, one per checkout.
# While open, pi/extensions/guard.ts asks `check` before each orchestrator code write: 0 allowed, 1 refused (reason on stdout),
# 3 none open. The start is a tree snapshot, so earlier changes are neither counted nor touched; state lives in the git dir.
# shortcut: shell writes are not seen, and done + start resets the count; upgrade if the events show it.
set -uo pipefail
LIMIT=150 # changed lines since the start (added + deleted); a first guess
S=$(dirname "$(readlink -f "$0")")
usage() { echo 'usage: cloz-small start "<task>" | done' >&2; exit 2; }
cmd=${1:-}
gitdir=$(git rev-parse --absolute-git-dir 2>/dev/null) || { echo "cloz-small: not in a git repo" >&2; [ "$cmd" = check ] && exit 3; exit 2; }
state=$gitdir/cloz-small
[ "$cmd" != check ] || [ -e "$state" ] || exit 3
[ "${CLOZ_WORKER:-}" != 1 ] || { echo "cloz-small: the inline path is the orchestrator's; a worker follows its ticket"; exit 1; }
. "$S/lib.sh"
changed() { git diff --no-renames "$@" -- ':(top)' ':(top,exclude).scratch'; }
total() { changed --numstat "$1" "$2" | awk '{n += $1 + $2} END {print n + 0}'; } # binary "-" counts 0

case $cmd in
  start)
    [ -n "${2:-}" ] || usage
    [ ! -e "$state" ] || { echo "cloz-small: already open ($(sed 1d "$state")); close it with cloz-small done" >&2; exit 1; }
    tree=$(snap_tree) && [ -n "$tree" ] || { echo "cloz-small: could not snapshot the checkout" >&2; exit 1; }
    printf '%s\n%s\n' "$tree" "$2" > "$state"
    "$S/emit.sh" small.start "task=$2"
    echo "small task open: $2 (close with cloz-small done)" ;;
  done)
    [ -e "$state" ] || { echo "cloz-small: no small task open" >&2; exit 1; }
    start=$(head -1 "$state"); now=$(snap_tree)
    changed --stat "$start" "$now" || exit 1
    "$S/emit.sh" small.done "task=$(sed 1d "$state")" "lines=$(total "$start" "$now")"
    rm -f "$state" ;;
  check)
    [ -n "${2:-}" ] || usage
    refuse() { echo "Small path: $1. Stop: use one worker (.scratch/small-<slug>/issues/01-<name>.md, then cloz-spawn) or the full flow (/skill:cloz-plan)."; exit 1; }
    rel=$(realpath -m --relative-to="$root" -- "$2"); as=$(realpath -ms --relative-to="$root" -- "$2") # link target and as written
    for p in "$rel" "$as"; do case $p in ..|../*|.git|.git/*) refuse "$p is not a repo file" ;; esac; done
    risk=$(python3 "$S/risk.py" --paths "$rel" "$as" 2>&1)
    [ "$risk" = low ] || refuse "risky path $rel (${risk:-risk check failed})"
    start=$(head -1 "$state"); now=$(snap_tree); ix=$(mktemp -u)
    # an ignored file is in no snapshot, so its writes would never add up
    git cat-file -e "$now:$rel" 2>/dev/null || ! git check-ignore -q --no-index -- "$root/$rel" || refuse "$rel is gitignored, so its changes cannot be counted"
    # the tree as it would be after this write
    new=$(export GIT_INDEX_FILE=$ix; blob=$(git hash-object -w --stdin) && git read-tree "$now" && git update-index --add --cacheinfo "100644,$blob,$rel" && git write-tree)
    rm -f "$ix"
    [ -n "$new" ] && n=$(total "$start" "$new") || refuse "the size of the change could not be measured"
    [ "$n" -le $LIMIT ] || refuse "the change since the start would be $n lines (limit $LIMIT)" ;;
  *) usage ;;
esac
