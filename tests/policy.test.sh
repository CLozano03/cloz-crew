#!/usr/bin/env bash
# Tests for rules/secrets.rule, policy-check.sh and the session choice of usage-log.sh.
set -uo pipefail
R=$(cd "$(dirname "$0")/.." && pwd); S=$R/scripts; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
. "$R/tests/env.sh"; export CLOZ_HOME=$T/home PI_CODING_AGENT_DIR=$T/pi; mkdir -p "$CLOZ_HOME" "$PI_CODING_AGENT_DIR/sessions/p"; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
r=$R/rules/secrets.rule
secret() { grep -Eiq -f <(sed -n 's/^pattern: *//p' "$r") <<<"$1"; }
while IFS= read -r l; do ok "+ trips: $l" 'secret "$l"'; done < <(sed -n 's/^+ //p' "$r")
while IFS= read -r l; do ok "- clean: $l" '! secret "$l"'; done < <(sed -n 's/^- //p' "$r")
# token values are told apart from design-token names by an unhyphenated run of 12+ characters
for v in 'abc123def456' '550e8400-e29b-41d4-a716-446655440000' 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.x-y'; do ok "token $v trips" 'secret "access_token: \"$v\""'; done
for v in 'state-warn' 'muted-foreground' 'sidebar-primary-foreground'; do ok "color token $v is clean" '! secret "token: \"$v\""'; done

# one case per credential kind (made-up values)
A=abcdefghij0123456789
for v in "github_pat_11ABCDEFG0123456789_$A" "ghs_$A" "ghu_$A" "ghr_$A" "sk-proj-ab_cd-$A" "sk-ant-api03-ab_cd-$A" \
  xox{b,p,a,r,s}-1234567890-abcdefghij ASIAABCDEFGHIJKLMNOP '"password": "made-up-one"' "'db_password': 'made-up-one'"; do ok "trips: $v" 'secret "k $v"'; done
for v in "task-proj-$A" 'eurasiaabcdefghijklmnopqrst' '"password": "$PASSWORD"' '"password": ""'; do ok "clean: $v" '! secret "$v"'; done

cd "$T" && git init -q repo && cd repo && git config user.email t@t && git config user.name t
mkdir -p .scratch/f/issues src; echo x > src/a.txt
printf 'Scope: src/\n- [ ] a\nBlocked by: none\n' > .scratch/f/issues/01-t.md
git add -A && git commit -qm init; . "$S/lib.sh"
report() { printf 'STATUS: DONE\nCHECKS: ok\n%s\n' "${1:-}" > "$CLOZ_DIR/inbox/01-t.md"; }
run() { out=$("$S/policy-check.sh" 01-t 2>&1); rc=$?; }
K=AKIAAAAAAAAAAAAAAAAA; K2=AKIABBBBBBBBBBBBBBBB
report; echo y >> src/a.txt; run; ok "clean diff: exit 0, silent" '[ $rc = 0 ] && [ -z "$out" ]'
echo "k = $K" >> src/a.txt; run; ok "credential in diff: exit 7 with file" '[ $rc = 7 ] && echo "$out" | grep -q "^secrets: src/a.txt: $K"'
git add src; run; ok "staged credential blocks" '[ $rc = 7 ]'; git reset -q; git checkout -q src
echo "k = $K" > src/new.txt; run; ok "credential in an untracked file blocks" '[ $rc = 7 ]'; rm src/new.txt
echo "++ $K" >> src/a.txt; run; ok "added line starting with + is scanned" '[ $rc = 7 ]'; git checkout -q src
# nothing else blocks, and neither the report nor the session is scanned
printf 'git push --force origin main\ngit reset --hard\nCLOZ_ANY_TICKET=1\n' >> src/a.txt; mkdir inbox; echo q > inbox/x.md
report "NOTES: $K"; run; ok "other rules, flow state and the report text do not block" '[ $rc = 0 ] && ! echo "$out" | grep -q secrets'
git checkout -q src; rm -r inbox; report
for d in rules tests pi/tests .pi; do mkdir -p $d; echo $K > $d/s; run; ok "$d/ is not scanned" '[ $rc = 0 ]'; rm -r "${d%%/*}"; done
echo z > other.txt; mkdir pi; echo z > pi/b; run
ok "outside Scope: one note, exit 0" '[ $rc = 0 ] && [ "$out" = "note: outside Scope of 01-t.md: other.txt pi/b" ]'; rm -r other.txt pi
# only what was not already there
printf 'k = %s\nkeep\n' "$K" > src/s.txt; git add -A; git commit -qm s
s() { printf '%s\n' "$@" > src/s.txt; run; }
s keep "    export k = $K # moved";   ok "moved and re-indented secret: passes" '[ $rc = 0 ]'
s keep "k = $K2";                     ok "another key blocks" '[ $rc = 7 ]'
s "k = $K" keep "j = $K";             ok "one more copy blocks" '[ $rc = 7 ]'
s "k = $K $K2" keep;                  ok "second secret on a matching line blocks" '[ $rc = 7 ]'
printf 'keep\n' > src/s.txt; echo "k = $K" >> src/a.txt; run; ok "moved to another file blocks" '[ $rc = 7 ]'
git checkout -q src; git mv src/s.txt src/s2.txt; run; ok "renamed file is scanned whole" '[ $rc = 7 ]'; git mv src/s2.txt src/s.txt
for p in 'k sk-aaaaaaaaaaaaaaaaaaaa-one|k sk-aaaaaaaaaaaaaaaaaaaa-two' 'password = "made-up-one"|password = "made-up-two"' 'password = "$PASSWORD"|password = "made-up-two"'; do
  printf '%s\n' "${p%|*}" > src/s.txt; git commit -qam p; s "${p#*|}"; ok "swap blocks: ${p#*|}" '[ $rc = 7 ]'; git checkout -q src; done
# worktree worker: the orchestrator's dirty files are not the worker's
echo $K > orchestrator-wip.txt; mkdir -p "$CLOZ_DIR/roots"; echo "$PWD" > "$CLOZ_DIR/roots/02-w"
cp .scratch/f/issues/01-t.md .scratch/f/issues/02-w.md
p=$("$S/wt.sh" new f 02-w); echo ok > "$p/src/b.txt"
ok "worktree: orchestrator WIP is not blamed on the worker" '"$S/policy-check.sh" 02-w >/dev/null'
echo $K > "$p/src/c.txt"; git -C "$p" add -A; git -C "$p" commit -qm c
ok "worktree: committed credential blocks" 'o=$("$S/policy-check.sh" 02-w); [ $? = 7 ] && echo "$o" | grep -q "^secrets: src/c.txt:"'
rm orchestrator-wip.txt
# base snapshot (no worktree): what was there at spawn is not the worker's
echo "$K" >> src/a.txt; echo "$K" > src/pre.txt; snap_tree > "$CLOZ_DIR/base-01-t" # spawn.sh does the same
run; ok "snapshot: pre-spawn dirty and untracked files pass" '[ $rc = 0 ]'
echo "$K2" >> src/a.txt; run; ok "snapshot: new change in a pre-dirty file blocks" '[ $rc = 7 ]'
rm "$CLOZ_DIR/base-01-t" src/pre.txt; git checkout -q src
# never clean by mistake
out=$(CLOZ_RULES=$T/nowhere "$S/policy-check.sh" 01-t 2>&1); ok "missing rule blocks" '[ $? = 7 ]'
mkdir "$T/bad"; echo 'pattern: a(b' > "$T/bad/secrets.rule"; echo y >> src/a.txt
out=$(CLOZ_RULES=$T/bad "$S/policy-check.sh" 01-t 2>&1); ok "bad pattern blocks" '[ $? = 7 ]'; git checkout -q src
out=$(CLOZ_BASE=no-such-ref "$S/policy-check.sh" 01-t 2>&1); ok "failing git blocks and says so" '[ $? = 7 ] && echo "$out" | grep -q "^policy-check: could not check"'
git init -q "$T/unborn"; echo "$T/unborn" > "$CLOZ_DIR/roots/01-t"; echo $K > "$T/unborn/a"
run; ok "repo with no commit: scanned" '[ $rc = 7 ] && echo "$out" | grep -q "^secrets: a:"'; rm "$CLOZ_DIR/roots/01-t"
# usage-log.sh reads the session of the newest run of the id (lib/session.mts)
OLD=2026-01-01T10-00-00-000Z_a NEW=2026-01-02T10-00-00-000Z_b
run_of() { jq -cn --arg t "<skill> Read x. Report to $CLOZ_DIR/inbox/01-t.md" --argjson n "$2" \
  '{message:{role:"user",content:$t}},{message:{role:"assistant",usage:{input:$n}}}' > "$PI_CODING_AGENT_DIR/sessions/p/$1.jsonl"; }
used() { echo '{"id":"01-t","kind":"pi","started":1,"start":{}}' > "$CLOZ_DIR/meta/01-t.json"; : > "$T/usage.jsonl"
  CLOZ_USAGE_LOG=$T/usage.jsonl "$S/usage-log.sh" record 01-t; jq .tokens.input "$T/usage.jsonl"; }
mkdir -p "$CLOZ_DIR/meta" "$CLOZ_DIR/tickets"
run_of $OLD 1; run_of $NEW 2; ok "relaunch: usage is the new run's" '[ "$(used)" = 2 ]'
rm "$PI_CODING_AGENT_DIR/sessions/p/$NEW.jsonl"; echo t > "$CLOZ_DIR/tickets/01-t"
ok "relaunch without a new session: the old usage is not recorded" '[ "$(used)" = null ]'
rec() { echo "{\"id\":\"$1\",\"kind\":\"x\",\"started\":$2,\"start\":{}}" > "$CLOZ_DIR/meta/$1.json"; (unset CLOZ_USAGE_LOG; "$S/usage-log.sh" record "$1"); }
rm -f "$CLOZ_HOME/usage.jsonl"; rec 02-t 1; rec 02-t 1; rec 02-t 2
ok "usage log is in CLOZ_HOME: one row per run, a second run of the same id counts" '[ "$(jq -c .started "$CLOZ_HOME/usage.jsonl" | xargs)" = "1 2" ]'
exit $fail
