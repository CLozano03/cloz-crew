#!/usr/bin/env bash
# policy-check.sh <task-id> -> exit 7 if the worker's diff adds a credential (rules/secrets.rule), else 0.
# Prints "secrets: <file>: <match>" per hit, and one "note: outside Scope ..." line (never blocks) when the ticket's
# "Scope:" (comma/space separated paths or shell globs; a dir covers its files) misses a changed file.
# Diff = working tree, untracked files included, vs CLOZ_BASE, else the worktree's base, the spawn snapshot or HEAD.
# rules/, tests/, pi/tests/, .scratch/ and .pi/ are not scanned. A check that cannot run blocks. CLOZ_RULES (tests).
set -euo pipefail
here=$(dirname "$(readlink -f "$0")")
id=${1:?usage: policy-check.sh <task-id>}
. "$here/lib.sh"
tmp=$(mktemp -d)
trap 'rc=$?; rm -rf "$tmp"; case $rc in 0|7) ;; *) echo "policy-check: could not check $id (exit $rc)"; exit 7;; esac' EXIT
. "$here/lib/secrets.sh"
secret_load "$here/../rules" || exit 7

main=$(cat "$CLOZ_DIR/roots/$id" 2>/dev/null || echo "$root")
dir=$main base=${CLOZ_BASE:-}
if [ -f "$CLOZ_DIR/wt/$id.env" ]; then # the worker's own worktree: its diff starts where its branch was cut
  mapfile -t w < <(. "$CLOZ_DIR/wt/$id.env"; printf '%s\n' "$base" "$path")
  dir=${w[1]:-$main} base=${CLOZ_BASE:-${w[0]:-}}
elif [ -z "$base" ] && [ -s "$CLOZ_DIR/base-$id" ]; then base=$(cat "$CLOZ_DIR/base-$id") # WIP at spawn is not the worker's
fi
cd "${dir:?}"
base=${base:-HEAD}
[ "$base" != HEAD ] || git rev-parse -q --verify HEAD >/dev/null || base=$(git hash-object -t tree /dev/null) # no commit yet
# a throwaway index holding the current tree, so new files are in the diff too (-p: git trusts the index mtime)
ix=$(git rev-parse --git-path index); [ ! -f "$ix" ] || cp -p "$ix" "$tmp/index"
export GIT_INDEX_FILE=$tmp/index
git add -A 2>/dev/null
git diff --cached --no-renames --name-only -z "$base" -- > "$tmp/files"
mapfile -d '' -t files < "$tmp/files"

hit=0
for f in "${files[@]}"; do
  ! secret_skip "$f" || continue
  secret_hits "$tmp" "$f" --cached "$base" > "$tmp/hits"
  while IFS= read -r m; do echo "secrets: $f: ${m:0:40}"; hit=1; done < "$tmp/hits"
done

t=$(compgen -G "$main/.scratch/*/issues/$id.md" | head -1 || true); scope=""
[ -z "$t" ] || scope=$(sed -n 's/^Scope: *//p' "$t" | head -1 | tr ',' ' ')
if [ -n "$scope" ]; then
  set -f; outside=()
  for f in "${files[@]}"; do
    case $f in .scratch/*|.pi/*) continue;; esac
    for g in $scope; do g=${g%/}; case $f in $g|$g/*) continue 2;; esac; done
    outside+=("$f")
  done
  [ ${#outside[@]} = 0 ] || echo "note: outside Scope of ${t##*/}: ${outside[*]}"
fi
[ $hit = 0 ] || exit 7
