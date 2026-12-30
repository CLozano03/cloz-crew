#!/usr/bin/env bash
# session.sh open <pid> | commit | up [n] | list | drop <n> [--force] -> own copy (git worktree) for a second session you open.
#   $CLOZ_DIR/copies/<n>/<repo>  the copy, on branch session/<n>, cut from the base branch; it shares the main checkout's state
#   $CLOZ_DIR/sessions/<pid>     live sessions: line 1 = process start time, line 2 = the checkout it works in
# open prints the copy to work in, or nothing (stay where you are). commit acts only inside a copy. up never pushes, stashes or forces.
set -euo pipefail
S=$(dirname "$(readlink -f "$0")")
git rev-parse -q --verify HEAD >/dev/null 2>&1 || exit 0 # no repository or no commit: nothing to do
top=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
mark=$(git rev-parse --path-format=absolute --git-path cloz-copy)
linked=0; [ "$(git rev-parse --path-format=absolute --git-dir)" = "$(git rev-parse --path-format=absolute --git-common-dir)" ] || linked=1
main=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
unset CLOZ_ORCH_DIR # sessions and copies belong to this repository
cd "$main"; . "$S/lib.sh"
C=$CLOZ_DIR/copies; R=$CLOZ_DIR/sessions
id_cfg=(); git config user.email >/dev/null || id_cfg=(-c user.name=cloz -c user.email=cloz@localhost)
die() { echo "cloz-session: $*" >&2; exit 1; }
lock() { mkdir -p "$C" "$R"; exec 9>>"$CLOZ_DIR/sessions.lock"; flock -w 60 9 || die "locked by another cloz-session"; }
started() { ps -o lstart= -p "$1" 2>/dev/null | xargs; }
live() { # -> checkouts of the live sessions; forgets the dead ones
  local f t p; for f in "$R"/*; do [ -f "$f" ] || continue; { read -r t; read -r p; } < "$f"
    if [ "$(started "${f##*/}")" = "$t" ]; then echo "$p"; else rm -f "$f"; fi; done; }
register() { printf '%s\n%s\n' "$(started "$1")" "$2" > "$R/$1"; }
copy() { local d; for d in "$C/$1"/*/; do [ -d "$d" ] && { echo "${d%/}"; return; }; done; return 1; }
gitpath() { git -C "$1" rev-parse --path-format=absolute --git-path "$2"; }
base_of() { cat "$(gitpath "$1" cloz-base)"; }
ahead() { git -C "$2" rev-list --count HEAD "session/$1" --not "$(base_of "$2")" -- 2>/dev/null || echo "?"; }
dirty() { git -C "$1" status --porcelain 2>/dev/null | wc -l; }
busy() { local f; for f in MERGE_HEAD rebase-merge rebase-apply CHERRY_PICK_HEAD; do [ ! -e "$(gitpath "$1" "$f")" ] || return 0; done; return 1; }
own() { echo "session/$(basename "$(dirname "$1")")"; }
on_own() { [ "$(git -C "$1" symbolic-ref -q --short HEAD)" = "$(own "$1")" ]; }
off() { echo "$1 is on $(git -C "$1" symbolic-ref -q --short HEAD || echo 'no branch'), not on $(own "$1")"; }
# checkout tree added -> added paths that would replace a file git does not track there, ignored ones included
clobbers() {
  local f q; while IFS= read -r -d '' f; do q=$f
    while :; do
      if [ -L "$1/$q" ] || [ -f "$1/$q" ] || { [ "$q" = "$f" ] && [ -e "$1/$q" ]; }; then
        [ -z "$(git -C "$1" --literal-pathspecs ls-files -o -- "$q")" ] || echo "$q"; fi
      [[ $q == */* ]] || break; q=${q%/*}
    done
  done < <(git -C "$main" diff -z --name-only --no-renames --diff-filter=A "$2" "$3") | sort -u
}
names() { git -C "$1" -c core.quotePath=false "${@:2}"; }

# old head -> "file (commit)" for each credential a commit would take into the base: history goes up, not only the end state
secrets() (
  . "$S/lib/secrets.sh"
  t=$(mktemp -d) || exit; trap 'rm -rf "$t"' EXIT
  secret_load "$S/../rules" >&2 || exit
  empty=$(git hash-object -t tree /dev/null) && git rev-list --parents "$1..$2" > "$t/commits" || exit
  while read -r c ps; do
    ps=${ps:-$empty}
    git diff --name-only --no-renames -z "${ps%% *}" "$c" > "$t/files" || exit
    while IFS= read -r -d '' f; do
      ! secret_skip "$f" || continue
      # a merge adds only what none of its parents had
      first=1
      for q in $ps; do
        secret_hits "$t" "$f" "$q" "$c" > "$t/one" || exit
        if [ $first = 1 ]; then cp "$t/one" "$t/all" || exit; first=0
        else LC_ALL=C comm -12 "$t/all" "$t/one" > "$t/both" && mv "$t/both" "$t/all" || exit; fi
      done
      [ ! -s "$t/all" ] || echo "$f (commit ${c:0:8})"
    done < "$t/files"
  done < "$t/commits"
)

link_in() { # copy: .scratch and installed dependencies are the main checkout's
  local p ex; ex=$(git rev-parse --path-format=absolute --git-path info/exclude); mkdir -p .scratch "$(dirname "$ex")"
  # shortcut: dependencies are shared, so installing in a copy changes main's too; install per copy if that ever bites.
  { echo .scratch; git ls-files -o -i --exclude-standard --directory | grep -E '(^|/)(node_modules|\.venv|venv|vendor)/$' || true; } | while read -r p; do
    p=${p%/}; [ ! -e "$1/$p" ] && [ -d "$1/$(dirname "$p")" ] || continue
    ln -s "$main/$p" "$1/$p"
    # a "name/" ignore rule does not match a symlink: without this the copy would commit it
    grep -qxF "/$p" "$ex" 2>/dev/null || echo "/$p" >> "$ex"
  done
}

commit() { # copy
  [ -z "$(git -C "$1" ls-files -u)" ] || die "unresolved conflicts in $1; nothing committed"
  [ ! -e "$(gitpath "$1" rebase-merge)" ] || die "rebase in progress in $1; nothing committed"
  git -C "$1" symbolic-ref -q HEAD >/dev/null || die "detached HEAD in $1; nothing committed"
  # only the copy's own branch: anything else (the base included) would get work without `up`
  if ! on_own "$1"; then [ "$(dirty "$1")" != 0 ] || return 0; die "$(off "$1"); nothing committed"; fi
  git -C "$1" add -A
  # a resolved merge is committed even with no change against HEAD
  if git -C "$1" diff --cached --quiet && [ ! -e "$(gitpath "$1" MERGE_HEAD)" ]; then return 0; fi
  git -C "$1" "${id_cfg[@]}" commit -q -m "cloz: session copy $(git -C "$1" diff --cached --name-only | sed -n '1,3p' | paste -sd' ')" >&2 ||
    die "commit failed in $1 (a git hook?)"
}

case ${1:-} in
  open) pid=${2:?pid}; lock
    if [ $linked = 1 ]; then [ ! -f "$mark" ] || register "$pid" "$top"; exit 0; fi # a worker's worktree or yours: not ours
    others=$(live)
    if [ -z "$others" ]; then register "$pid" "$main"; exit 0; fi
    base=$(base_branch)
    git show-ref --verify -q "refs/heads/$base" || die "no local base branch '$base'"
    path=
    for d in "$C"/*/; do [ -d "$d" ] || continue; n=$(basename "$d")
      # a copy whose ignored files are in the way of the base is left alone
      if p=$(copy "$n") && ! grep -qxF "$p" <<<"$others" && ! busy "$p" && [ "$(dirty "$p")" = 0 ] && [ "$(ahead "$n" "$p")" = 0 ] &&
        git -C "$p" checkout -q --no-overwrite-ignore "session/$n" >&2 && git -C "$p" merge -q --ff-only --no-overwrite-ignore "$base" >&2; then
        path=$p; break; fi
    done
    if [ -z "$path" ]; then
      n=1; while [ -e "$C/$n" ] || git show-ref --verify -q "refs/heads/session/$n"; do n=$((n+1)); done
      path=$C/$n/$(basename "$main"); git worktree add -q -b "session/$n" "$path" "$base" >&2; fi
    echo "$main" > "$(gitpath "$path" cloz-copy)"; echo "$base" > "$(gitpath "$path" cloz-base)"
    link_in "$path"; register "$pid" "$path"; echo "$path";;
  commit) [ ! -f "$mark" ] || commit "$top";;
  up) n=${2:-}
    if [ -z "$n" ]; then [ -f "$mark" ] || die "usage: cloz-session up <n> (see cloz-session list)"; n=$(basename "$(dirname "$top")"); fi
    lock; p=$(copy "$n") || die "no copy $n"
    on_own "$p" || die "not pushed up: $(off "$p")"
    commit "$p"; base=$(base_of "$p"); old=$(git rev-parse --verify "refs/heads/$base"); head=$(git -C "$p" rev-parse HEAD)
    ! git merge-base --is-ancestor "$head" "$old" || { echo "copy $n: nothing to push up to $base"; exit 0; }
    found=$(secrets "$old" "$head") || die "not pushed up: could not check for credentials"
    [ -z "$found" ] || die "not pushed up: credential (rules/secrets.rule) in: $(paste -sd, <<<"$found"). Take it out of the file, run: git -C $p reset --soft $(git merge-base "$old" "$head") ; then up again."
    out=$(git -c core.quotePath=false merge-tree --write-tree --name-only --no-messages "$old" "$head") ||
      die "not pushed up: conflict with $base in: $(sed 1d <<<"$out" | paste -sd' '). Merge $base into the copy, resolve, run again."
    tree=$(sed -n 1p <<<"$out")
    at=$(git worktree list --porcelain | awk -v b="branch refs/heads/$base" '/^worktree /{w=substr($0,10)} $0==b{print w}')
    changed=$(names "$main" diff --name-only --no-renames "$old" "$tree" | sort)
    for w in "$main" ${at:+"$at"}; do
      loose=$({ names "$w" diff --name-only --no-renames HEAD; names "$w" diff --name-only --no-renames --cached
        names "$w" ls-files -o --exclude-standard; } | sort -u)
      both=$(comm -12 <(echo "$changed") <(echo "$loose") | paste -sd' ')
      [ -z "$both" ] || die "not pushed up: uncommitted in $w: $both. Commit or discard them there first."
      lost=$(clobbers "$w" "$old" "$tree" | paste -sd' ')
      [ -z "$lost" ] || die "not pushed up: would overwrite untracked or ignored files in $w: $lost. Move them away first."
      ! busy "$w" || die "not pushed up: a merge or rebase is in progress in $w"
    done
    msg="cloz: session copy $n into $base"
    if [ -n "$at" ]; then
      if ! git -C "$at" "${id_cfg[@]}" merge -q --ff --no-autostash --no-edit -m "$msg" "$head" >&2; then
        ! busy "$at" || git -C "$at" merge --abort
        die "not pushed up: git refused the merge in $at (see above)"; fi
    else
      new=$head; git merge-base --is-ancestor "$old" "$head" || new=$(git "${id_cfg[@]}" commit-tree "$tree" -p "$old" -p "$head" -m "$msg")
      git update-ref "refs/heads/$base" "$new" "$old"
    fi
    git -C "$p" merge -q --ff-only --no-overwrite-ignore "$base" >/dev/null 2>&1 || true
    echo "copy $n pushed up to $base (local; nothing sent to a remote)";;
  list)
    w=; while read -r k v; do case $k in
      worktree) w=$v; b=detached;; branch) b=${v#refs/heads/};;
      '') [ -d "$w" ] || continue; d=$(dirty "$w"); [ "$d" = 0 ] || echo "uncommitted: $w ($b): $d file(s)";;
    esac; done < <(git worktree list --porcelain)
    for d in "$C"/*/; do [ -d "$d" ] || continue; n=$(basename "$d"); p=$(copy "$n") || continue; k=$(ahead "$n" "$p")
      [ "$k" = 0 ] || echo "not pushed up: copy $n: $k commit(s) (cloz-session up $n)"; done;;
  drop) n=${2:?n}; lock; p=$(copy "$n") || die "no copy $n"
    ! live | grep -xF "$p" >/dev/null || die "copy $n has a live session"
    [ "${3:-}" = --force ] || { [ "$(dirty "$p")" = 0 ] && [ "$(ahead "$n" "$p")" = 0 ]; } || die "copy $n has work not pushed up (--force discards it)"
    git worktree remove --force "$p"; rmdir "$C/$n"; git branch -q -D "session/$n"; echo "dropped copy $n";;
  *) echo "usage: cloz-session open <pid> | commit | up [n] | list | drop <n> [--force]" >&2; exit 2;;
esac
