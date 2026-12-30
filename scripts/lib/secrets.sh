# Sourced by policy-check.sh and session.sh: what a diff adds that matches rules/secrets.rule.

# secret_load <rules-dir> -> SECRET_PATS; fails with no pattern. CLOZ_RULES (tests) overrides the dir.
secret_load() {
  local rule=${CLOZ_RULES:-$1}/secrets.rule
  mapfile -t SECRET_PATS < <(sed -n 's/\r$//; s/^pattern: *//p' "$rule")
  [ ${#SECRET_PATS[@]} -gt 0 ] || { echo "no pattern in $rule"; return 1; }
}
# paths that are not scanned
secret_skip() { case $1 in rules/*|tests/*|pi/tests/*|.scratch/*|.pi/*) return 0;; esac; return 1; }
# every credential in a file, with what is glued after it (a longer key is another key)
secret_uses() { local p; for p in "${SECRET_PATS[@]}"; do LC_ALL=C grep -aEio -e "($p)"'[A-Za-z0-9_+/=\\-]*' "$1" || [ $? = 1 ] || exit; done | LC_ALL=C sort; }
# secret_hits <tmpdir> <file> <git diff revs...> -> the credentials the diff adds to the file, sorted
# Callers in an `||` context have no errexit: every step that can fail returns.
secret_hits() {
  local t=$1 f=$2; shift 2
  git diff -U0 --text --no-renames --no-color --no-ext-diff --no-textconv "$@" -- ":(top,literal)$f" > "$t/diff" || return
  : > "$t/add"; : > "$t/del"
  LC_ALL=C awk -v a="$t/add" -v d="$t/del" '/^diff /{h=0} /^@@/{h=1; next} h && /^\+/{print substr($0,2) > a} h && /^-/{print substr($0,2) > d}' "$t/diff" || return
  secret_uses "$t/add" > "$t/new" || return; secret_uses "$t/del" > "$t/old" || return
  # only what was not already there: a removed use excuses one equal added use of the same file (moved or re-indented)
  LC_ALL=C comm -23 "$t/new" "$t/old"
}
