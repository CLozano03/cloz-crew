#!/usr/bin/env bash
# Tests: herdr agent names from task-ids, Jira alias + sprint trace (stub jira CLI), default feature. No herdr, no network.
# Run: tests/names-jira.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home; mkdir -p "$CLOZ_HOME" "$T/bin"; unset HERDR_ENV CLOZ_FEATURE CLOZ_ANY_TICKET; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
. "$S/lib/names.sh"
# --- agent_name
re='^[a-z][a-z0-9_-]{0,31}$'
ok "ticket basename -> valid name with t prefix" '[ "$(agent_name 01-adapter-multi-app)" = t01-adapter-multi-app ]'
ok "already valid stays unchanged (t01)"        '[ "$(agent_name t01)" = t01 ]'
ok "uppercase and symbols are sanitized"        '[ "$(agent_name "03_API Roles!")" = t03_api-roles- ]'
long=01-un-ticket-con-un-nombre-extremadamente-largo-para-herdr
ok "long name is cut to 32 and valid"           'n=$(agent_name $long); [[ $n =~ $re ]] && [ ${#n} = 32 ]'
ok "idempotent on long and short"               'for i in $long 01-x t01 "A b"; do [ "$(agent_name "$(agent_name "$i")")" = "$(agent_name "$i")" ] || exit 1; done'
ok "different long ids do not collide"          '[ "$(agent_name ${long}a)" != "$(agent_name ${long}b)" ]'
# --- repo with two features
cd "$T" && git init -q repo && cd repo
mk() { mkdir -p .scratch/$1/issues; echo s > .scratch/$1/spec.md ; printf 'spec\ntickets\n' > .scratch/$1/.approved; printf '# %s: x\n\n**Blocked by:** None\n\n- [ ] ok\n' "$2" > .scratch/$1/issues/$2-x.md; }
mk old 01; sleep 1.1; mk new 01
out=$("$S/status.sh" 2>"$T/err")
ok "several features: no error, picks the newest"  'echo "$out" | grep -q "0/1 listos" && grep -q "feature: new" "$T/err"'
ok "stderr names the other features and the override" 'grep -q "CLOZ_FEATURE" "$T/err" && grep -q "old" "$T/err"'
ok "feature name as argument"                      '"$S/status.sh" old >/dev/null 2>&1'
ok "CLOZ_FEATURE overrides, no guessing note"      '[ -z "$(CLOZ_FEATURE=old "$S/status.sh" 2>&1 >/dev/null)" ]'
ok "unknown feature name -> exit 2"                '"$S/status.sh" nope >/dev/null 2>&1; [ $? = 2 ]'
ok "ticket-check with no args uses the current feature" '"$S/ticket-check.sh" >/dev/null 2>&1'
ok "ticket-check accepts a feature name"           '"$S/ticket-check.sh" old >/dev/null 2>&1'
printf '# 02: bad\n' > .scratch/new/issues/02-bad.md
ok "ticket-check no args catches a bad ticket (6)" '"$S/ticket-check.sh" >/dev/null 2>&1; [ $? = 6 ]'
rm .scratch/new/issues/02-bad.md
# --- jira with a stub CLI
cat > "$T/bin/jira" <<'S'
#!/usr/bin/env bash
echo "$*" >> "$STUB_LOG"
case "$1 $2" in
  "issue create") n=$(cat "$STUB_N" 2>/dev/null || echo 10); n=$((n+1)); echo $n > "$STUB_N"; echo "https://x/browse/SCRUM-$n";;
  "sprint list") [ "${STUB_NOSPRINT:-0}" = 1 ] || printf '42\tSprint 7\tactive\n';;
  "sprint add") [ "${STUB_ADDFAIL:-0}" = 1 ] && exit 1; exit 0;;
  "issue move"|"issue comment") exit 0;;
esac
[ "$1" = me ] && echo me@x
exit 0
S
chmod +x "$T/bin/jira"; export PATH="$T/bin:$PATH" STUB_LOG=$T/jira.log STUB_N=$T/n CLOZ_JIRA_PROJECT=SCRUM HOME=$T/h; mkdir -p $HOME
J="$S/jira.sh"
out=$("$J" sync new .scratch/new/issues/01-x.md); ok "sync prints id, key and the sprint" 'echo "$out" | grep -q "^01-x SCRUM-1[0-9] (sprint 42)$"'
ok "sprint add was really called"         'grep -q "^sprint add 42 SCRUM-" "$STUB_LOG"'
before=$(grep -c "sprint add" "$STUB_LOG"); "$J" sync new .scratch/new/issues/01-x.md >/dev/null
ok "re-sync is idempotent (no second sprint add)" '[ "$(grep -c "sprint add" "$STUB_LOG")" = "$before" ]'
k=$("$J" key 01-x)
ok "alias with no spawn record is ignored" '[ -z "$("$J" key 01)" ]'
. "$S/lib.sh"; mkdir -p "$CLOZ_DIR/tickets"; for i in 01 t01 t1; do realpath .scratch/new/issues/01-x.md > "$CLOZ_DIR/tickets/$i"; done
ok "review id finds its ticket's key"     '[ "$("$J" key 01-x-review)" = "$k" ] && [ "$("$J" key 01-review)" = "$k" ]'
ok "exact id finds the key"               '[ -n "$k" ]'
ok "alias tNN finds the same key"         '[ "$("$J" key t01)" = "$k" ] && [ "$("$J" key 01)" = "$k" ] && [ "$("$J" key t1)" = "$k" ]'
mkdir -p "$CLOZ_DIR/wt"; echo feature=new > "$CLOZ_DIR/wt/t001.env"; echo feature=nope > "$CLOZ_DIR/wt/001.env"
ok "wt env proves a short id without a record" '[ "$("$J" key t001)" = "$k" ] && [ -z "$("$J" key 001)" ]'
ok "unknown alias finds nothing"          '[ -z "$("$J" key t09)" ]'
: > "$STUB_LOG"; "$J" move t01 review "cloz: worker DONE"
ok "move via tNN transitions the real issue" 'grep -q "^issue move $k In Review" "$STUB_LOG"'
mk other 05; out=$(env STUB_NOSPRINT=1 "$J" sync other .scratch/other/issues/05-x.md 2>&1)
ok "no active sprint is reported, not silent"    'echo "$out" | grep -q "(no sprint: none active)"'
out=$(env STUB_ADDFAIL=1 "$J" sync other .scratch/other/issues/05-x.md 2>&1)
ok "a failed sprint add is retried and reported" 'echo "$out" | grep -q "(no sprint: add failed)"'
out=$("$J" sync other .scratch/other/issues/05-x.md 2>&1)
ok "retry succeeds later and is recorded"        'echo "$out" | grep -q "(sprint 42)"'
exit $fail
