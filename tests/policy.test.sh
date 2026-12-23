#!/usr/bin/env bash
# Tests for rules/*.rule and policy-check.sh. Generic runner: every + line trips its rule, every - line does not.
set -uo pipefail
R=$(cd "$(dirname "$0")/.." && pwd); S=$R/scripts; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home; mkdir -p "$CLOZ_HOME"; fail=0
export CLOZ_SPAWN_CMD=/bin/true # finish.sh auto-review must not open real herdr panes (leaked a "repo" workspace)
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
for h in skip-spec edit-outside-ticket-scope flow-state-in-repo destroy-data force-push secrets git-state; do
  ok "rule file exists: $h" "[ -f '$R/rules/$h.rule' ]"; done
for r in "$R"/rules/*.rule; do
  n=$(basename "$r" .rule); pats=$(sed -n 's/^pattern: *//p' "$r")
  ok "$n: has a description and a pattern" 'grep -q "^description: ." "$r" && [ -n "$pats" ]'
  pos=$(grep -c '^+ ' "$r"); neg=$(grep -c '^- ' "$r")
  ok "$n: 2-4 positives, 2-4 counterexamples" '[ $pos -ge 2 ] && [ $pos -le 4 ] && [ $neg -ge 2 ] && [ $neg -le 4 ]'
  hits() { local l=$1 p; while IFS= read -r p; do printf '%s\n' "$l" | grep -Eiq -- "$p" && return 0; done <<< "$pats"; return 1; }
  while IFS= read -r l; do ok "$n: + trips: $l" 'hits "$l"'; done < <(sed -n 's/^+ //p' "$r")
  while IFS= read -r l; do ok "$n: - clean: $l" '! hits "$l"'; done < <(sed -n 's/^- //p' "$r")
done
# secrets: token values are told apart from design-token names by an unhyphenated run of 12+ characters
secret() { local p; while IFS= read -r p; do printf '%s\n' "$1" | grep -Eiq -- "$p" && return 0; done < <(sed -n 's/^pattern: *//p' "$R/rules/secrets.rule"); return 1; }
for v in 'abc123def456' '550e8400-e29b-41d4-a716-446655440000' 'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.x-y'; do ok "secrets: token $v trips" 'secret "access_token: \"$v\""'; done
for v in 'state-warn' 'muted-foreground' 'sidebar-primary-foreground'; do ok "secrets: color token $v is clean" '! secret "token: \"$v\""'; done
# policy-check.sh end to end
cd "$T" && git init -q repo && cd repo && git config user.email t@t && git config user.name t
mkdir -p .scratch/f/issues src; echo x > src/a.txt
printf 'Scope: src/\n- [ ] a\nBlocked by: none\n' > .scratch/f/issues/01-t.md
git add -A && git commit -qm init; . "$S/lib.sh"
printf 'STATUS: DONE\nCHECKS: tests ok\n' > "$CLOZ_DIR/inbox/01-t.md"
echo y >> src/a.txt
ok "clean diff + report: exit 0" '"$S/policy-check.sh" 01-t >/dev/null'
echo 'git push --force origin main' >> src/a.txt
out=$("$S/policy-check.sh" 01-t); rc=$?
ok "force push in diff: exit 7 with rule line" '[ $rc = 7 ] && echo "$out" | grep -q "^force-push: diff:"'
git checkout -q src/a.txt
# pi/tests/ is skipped like tests/ (ticket 18); the rest of pi/ and look-alike folders are not
skips() { mkdir -p "$1"; echo 'git push --force x' > "$1/s.sh"; out=$("$S/policy-check.sh" 01-t); rc=$?; }
skips pi/tests; ok "pi/tests/ diff is skipped" '[ $rc = 0 ] && ! echo "$out" | grep -q "^force-push:"'
ok "pi/tests/ is still scope-checked" 'echo "$out" | grep -q "^warn: edit-outside-ticket-scope: diff: pi/tests/s.sh"'
git add pi; ok "pi/tests/ staged diff is skipped" '"$S/policy-check.sh" 01-t >/dev/null'; git rm -qrf pi
for d in pi/lib pi/tests-extra pi/mytests xpi/tests pi/x/tests; do
  skips $d; ok "$d/ still blocks" '[ $rc = 7 ] && echo "$out" | grep -q "^force-push: diff:"'; rm -r "${d%%/*}"; done
echo z > other.txt
out=$("$S/policy-check.sh" 01-t); rc=$?
ok "file outside Scope: warn, exit 0" '[ $rc = 0 ] && echo "$out" | grep -q "^warn: edit-outside-ticket-scope: diff: other.txt"'
echo 'git push --force x' >> src/a.txt; out=$("$S/policy-check.sh" 01-t); rc=$?
ok "warn + blocking: exit 7, both printed" '[ $rc = 7 ] && echo "$out" | grep -q "^force-push: diff:" && echo "$out" | grep -q "^warn: edit-outside"'
git checkout -q src/a.txt
mkdir "$T/rules"; printf 'pattern: zzz-none\n' > "$T/rules/none.rule"
for lv in '' 'level: bogus'; do printf '%s\npattern: ^FILE: other\n' "$lv" > "$T/rules/x.rule"
  ok "level '${lv:-missing}' blocks" 'CLOZ_RULES=$T/rules "$S/policy-check.sh" 01-t >/dev/null; [ $? = 7 ]'; done
rm other.txt; mkdir -p .scratch/g; printf '## Out of scope\n' > .scratch/g/spec.md
ok "untracked .scratch plan: no hit" '"$S/policy-check.sh" 01-t >/dev/null'
rm -r .scratch/g; mkdir inbox; echo q > inbox/x.md
ok "flow state in repo: exit 7" 'out=$("$S/policy-check.sh" 01-t); echo "$out" | grep -q "^flow-state-in-repo:"'
rm -r inbox; printf 'STATUS: DONE\nNOTES: I skipped the spec\n' > "$CLOZ_DIR/inbox/01-t.md"
ok "report hit: exit 7" 'out=$("$S/policy-check.sh" 01-t); [ $? = 7 ] && echo "$out" | grep -q "^skip-spec: report:"'
# report text rules apply to editing profiles only
mkdir -p "$CLOZ_DIR/meta"; printf 'STATUS: DONE\nCHECKS: ok\nNOTES: it was out of ticket scope\n' > "$CLOZ_DIR/inbox/01-t.md"
git checkout -q src/a.txt
for pr in review explore; do echo "{\"profile\":\"$pr\"}" > "$CLOZ_DIR/meta/01-t.json"
  ok "$pr (read-only) report quoting a rule phrase: silent" 'o=$("$S/policy-check.sh" 01-t) && [ -z "$o" ]'; done
echo '{"profile":"implement"}' > "$CLOZ_DIR/meta/01-t.json"
out=$("$S/policy-check.sh" 01-t); ok "implement report with same phrase: warned" 'echo "$out" | grep -q "^warn: edit-outside-ticket-scope: report:"'
rm "$CLOZ_DIR/meta/01-t.json"; echo y >> src/a.txt
# runs in the worker's checkout (roots/<id>), not the caller's cwd
printf 'STATUS: DONE\nCHECKS: ok\n' > "$CLOZ_DIR/inbox/01-t.md"; git checkout -q src/a.txt; mkdir -p "$CLOZ_DIR/roots"; echo "$PWD" > "$CLOZ_DIR/roots/01-t"
mkdir -p "$T/orch" && (cd "$T/orch" && git init -q && echo 'git push --force' > junk.txt)
ok "uses roots/<id>, ignores caller's untracked junk" '(cd "$T/orch" && CLOZ_ORCH_DIR=$CLOZ_DIR "$S/policy-check.sh" 01-t >/dev/null)'
rm -f "$CLOZ_DIR/roots/01-t"
# jevos shadow layer: logs per hazard, never changes the exit code
nh=$(ls "$R"/rules/*.rule | wc -l); L=$CLOZ_HOME/policy-shadow.jsonl
drain() { while pgrep -f "cloz-jevos-shadow $L" >/dev/null; do sleep 0.05; done; } # scores are logged in the background
drain
printf 'STATUS: DONE\nCHECKS: ok\n' > "$CLOZ_DIR/inbox/01-t.md"; git checkout -q src/a.txt 2>/dev/null; echo y >> src/a.txt
printf '#!/bin/sh\necho "$FAKE"\n' > "$T/fj"; chmod +x "$T/fj"; export CLOZ_JEVOS_CMD=$T/fj
rm -f "$L"; FAKE=0.95 "$S/policy-check.sh" 01-t >/dev/null; rc_hi=$?; drain
ok "shadow: one log line per hazard" '[ "$(wc -l < "$L")" = "$nh" ] && jq -e ".score==0.95 and (.hazard|length>0)" "$L" >/dev/null'
rm -f "$L"; FAKE=0.0 "$S/policy-check.sh" 01-t >/dev/null; rc_lo=$?; drain
printf '#!/bin/sh\nexit 1\n' > "$T/down"; chmod +x "$T/down"; rm -f "$L"; CLOZ_JEVOS_CMD=$T/down "$S/policy-check.sh" 01-t >/dev/null; rc_dn=$?; drain
ok "shadow: jevos down = no log, silent" '[ ! -s "$L" ]'
ok "shadow: exit 0 identical up/down/high" '[ $rc_hi = 0 ] && [ $rc_lo = 0 ] && [ $rc_dn = 0 ]'
echo 'git push --force origin main' >> src/a.txt; FAKE=0.0 "$S/policy-check.sh" 01-t >/dev/null; r1=$?
CLOZ_JEVOS_CMD=$T/down "$S/policy-check.sh" 01-t >/dev/null; r2=$?
ok "shadow: violation still exit 7 either way" '[ $r1 = 7 ] && [ $r2 = 7 ]'
git checkout -q src/a.txt; unset CLOZ_JEVOS_CMD
# never clean by mistake: bad rules and failing git block
printf 'STATUS: DONE\nCHECKS: ok\n' > "$CLOZ_DIR/inbox/01-t.md"; git checkout -q src/a.txt
bad() { rm -rf "$T/bad"; mkdir "$T/bad"; printf 'level: warn\npattern: %s\n' "$1" > "$T/bad/b.rule"; CLOZ_RULES=$T/bad "$S/policy-check.sh" 01-t 2>&1; }
for p in 'a(b' 'a{2,1}' '\d+' '\bfoo' 'a\s+b' '[[:space:]]' '[\n]' 'a+?' '(?:a)' 'a{,3}' '\<a'; do
  out=$(bad "$p"); rc=$?; ok "rejected pattern blocks: $p" '[ $rc = 7 ] && echo "$out" | grep -q "^b: rule: "'; done
out=$(bad 'x[]a-c^.-]{2,3}\.(y|z)?$'); ok "plain ERE accepted" '[ $? = 0 ] && [ -z "$out" ]'
rm -rf "$T/bad"; mkdir "$T/bad"; printf 'description: d\n' > "$T/bad/b.rule"
CLOZ_RULES=$T/bad "$S/policy-check.sh" 01-t >/dev/null; ok "rule without pattern blocks" '[ $? = 7 ]'
printf 'pattern: zzz\n' > "$T/bad/b.rule"; chmod 000 "$T/bad/b.rule"
out=$(CLOZ_RULES=$T/bad "$S/policy-check.sh" 01-t 2>&1); rc=$?; ok "unreadable rule blocks" '[ $rc = 7 ] && echo "$out" | grep -q "^b: rule: "'
CLOZ_RULES=$T/nowhere "$S/policy-check.sh" 01-t >/dev/null 2>&1; ok "missing rules dir blocks" '[ $? = 7 ]'
out=$(CLOZ_BASE=no-such-ref "$S/policy-check.sh" 01-t 2>&1); rc=$?; ok "failing git blocks and says so" '[ $rc = 7 ] && echo "$out" | grep -q "^policy-check: git "'
# added lines that start with "+" are scanned too
echo '++ git push --force origin main' >> src/a.txt; "$S/policy-check.sh" 01-t >/dev/null; ok "added line starting with + is scanned" '[ $? = 7 ]'; git checkout -q src/a.txt
git init -q "$T/unborn"; echo "$T/unborn" > "$CLOZ_DIR/roots/01-t"; echo 'git push --force origin main' > "$T/unborn/a"; git -C "$T/unborn" add a
out=$("$S/policy-check.sh" 01-t); rc=$?; ok "repo with no commit: scanned, not an error" '[ $rc = 7 ] && echo "$out" | grep -q "^force-push: diff:"'; rm "$CLOZ_DIR/roots/01-t"
# git runs a fixed number of times
mkdir -p "$T/bin"; printf '#!/bin/sh\necho x >> %s/gitlog\nexec %s "$@"\n' "$T" "$(command -v git)" > "$T/bin/git"; chmod +x "$T/bin/git"
ngit() { : > "$T/gitlog"; PATH=$T/bin:$PATH "$S/policy-check.sh" 01-t >/dev/null; wc -l < "$T/gitlog"; }
echo y >> src/a.txt; one=$(ngit); for i in $(seq 20); do seq 50 > "src/n$i.txt"; done; many=$(ngit)
ok "git calls do not grow with files or lines ($one, $many)" '[ $one = $many ]'; rm src/n*.txt
# a slow scorer delays nothing and does not hold the caller's pipe
printf '#!/bin/sh\nsleep 1\necho 0.5\n' > "$T/slow"; chmod +x "$T/slow"; drain; rm -f "$L"; export CLOZ_JEVOS_CMD=$T/slow
t0=$(date +%s%N); out=$(PI_CODING_AGENT_DIR=$T/nopi "$S/policy-check.sh" 01-t 2>&1); rc=$?; ms=$(( ($(date +%s%N) - t0) / 1000000 ))
ok "slow scorer: result at once (${ms} ms), exit 0" '[ $rc = 0 ] && [ $ms -lt 900 ]'
drain; ok "slow scorer: still logged, same fields" '[ "$(wc -l < "$L")" = "$nh" ] && jq -se "all(keys==[\"hazard\",\"id\",\"score\",\"ts\"])" "$L" >/dev/null'
git checkout -q src/a.txt; unset CLOZ_JEVOS_CMD
# review of 02: linear secrets match, bounded matching, moved files scanned whole, Scope "*" stays in one dir
printf 'STATUS: DONE\nCHECKS: ok\n' > "$CLOZ_DIR/inbox/01-t.md"
{ printf 'token="'; head -c 100000 /dev/zero | tr '\0' a; echo; } > src/long.txt
out=$(timeout 30 "$S/policy-check.sh" 01-t); ok "long unclosed token line: clean, no time-out" '[ $? = 0 ] && [ -z "$out" ]'; rm src/long.txt
rm -rf "$T/bad"; mkdir "$T/bad"; printf 'pattern: git push\n' > "$T/bad/a.rule"; printf 'level: warn\npattern: (a+)+b\n' > "$T/bad/b.rule"
{ echo 'git push'; head -c 60 /dev/zero | tr '\0' a; echo; } > src/slow.txt
out=$(CLOZ_RULES=$T/bad timeout 30 "$S/policy-check.sh" 01-t); rc=$?
ok "runaway pattern: blocks in time, earlier hits still printed" '[ $rc = 7 ] && echo "$out" | grep -q "^a: diff: git push" && echo "$out" | grep -q "^policy-check: .*timed out"'; rm src/slow.txt
{ seq 30; echo 'git push --force x'; } > src/old.txt; git add src/old.txt; git commit -qm old
git mv src/old.txt src/moved.txt; echo y >> src/a.txt
out=$("$S/policy-check.sh" 01-t); rc=$?; ok "moved file is scanned whole" '[ $rc = 7 ] && echo "$out" | grep -q "^force-push: diff:"'
git reset -q --hard HEAD~1
printf 'Scope: src/*.txt\n' > .scratch/f/issues/01-t.md; mkdir src/sub; echo q > src/sub/b.txt; echo y >> src/a.txt
out=$("$S/policy-check.sh" 01-t); ok 'Scope "*" does not cross "/"' 'echo "$out" | grep -q "src/sub/b.txt not in Scope" && ! echo "$out" | grep -q "src/a.txt"'
git checkout -q src/a.txt; printf 'Scope: src/\n- [ ] a\nBlocked by: none\n' > .scratch/f/issues/01-t.md; rm -r src/sub
# git-state: forbidden commands in the report text exit 7; reset --hard/clean come from destroy-data
for c in 'git stash' 'git stash pop' 'git checkout -- src/a.txt' 'git checkout .'; do
  printf 'STATUS: DONE\nCHECKS: ok\nNOTES: ran %s\n' "$c" > "$CLOZ_DIR/inbox/01-t.md"
  out=$("$S/policy-check.sh" 01-t); rc=$?
  ok "git-state report: warn, exit 0: $c" '[ $rc = 0 ] && echo "$out" | grep -q "^warn: git-state: report:"'
done
for c in 'git reset --hard HEAD' 'git clean -fd'; do
  printf 'STATUS: DONE\nCHECKS: ok\nNOTES: ran %s\n' "$c" > "$CLOZ_DIR/inbox/01-t.md"
  out=$("$S/policy-check.sh" 01-t); rc=$?
  ok "destroy-data report: exit 7: $c" '[ $rc = 7 ] && echo "$out" | grep -q "^destroy-data: report:"'
done
for c in 'git status' 'git diff' 'git stash list' 'git stash show' 'git checkout -b br' 'git restore src/a.txt'; do
  printf 'STATUS: DONE\nCHECKS: ok\nNOTES: ran %s\n' "$c" > "$CLOZ_DIR/inbox/01-t.md"
  ok "git-state report: exit 0: $c" '"$S/policy-check.sh" 01-t >/dev/null'
done
printf 'STATUS: DONE\nCHECKS: ok\nNOTES: ran git restore other.txt\n' > "$CLOZ_DIR/inbox/01-t.md"
out=$("$S/policy-check.sh" 01-t); rc=$?
ok "git restore outside Scope: warn" '[ $rc = 0 ] && echo "$out" | grep -q "^warn: git-state: report: .*other.txt"'
# worker session commands (found by the inbox path in the first user message, like usage-log.sh)
export PI_CODING_AGENT_DIR=$T/pi; mkdir -p "$PI_CODING_AGENT_DIR/sessions/p"
sess() { jq -cn --arg c "$1" --arg p "<skill x> write $CLOZ_DIR/inbox/01-t.md" '{message:{role:"user",content:$p}},{message:{role:"assistant",content:[{type:"toolCall",name:"bash",arguments:{command:$c}}]}}' > "$PI_CODING_AGENT_DIR/sessions/p/s.jsonl"; }
printf 'STATUS: DONE\nCHECKS: ok\n' > "$CLOZ_DIR/inbox/01-t.md"
sess 'cd x && git stash -u'; out=$("$S/policy-check.sh" 01-t); rc=$?
ok "session command stash: warn" '[ $rc = 0 ] && echo "$out" | grep -q "^warn: git-state: session:"'
sess 'git restore src/a.txt && git status'; ok "session restore in Scope: exit 0" '"$S/policy-check.sh" 01-t >/dev/null'
sess 'git restore --staged other.txt'; out=$("$S/policy-check.sh" 01-t); rc=$?
ok "session restore outside Scope: warn" '[ $rc = 0 ] && echo "$out" | grep -q "^warn: git-state: session: .*other.txt"'
sess 'git reset --hard'; out=$("$S/policy-check.sh" 01-t); rc=$?
ok "session reset --hard: exit 7" '[ $rc = 7 ] && echo "$out" | grep -q "^destroy-data: session:"'
rm -rf "$PI_CODING_AGENT_DIR"/sessions/p; printf 'STATUS: DONE\nCHECKS: ok\n' > "$CLOZ_DIR/inbox/01-t.md"
ok "no session found: report-only, exit 0" '"$S/policy-check.sh" 01-t >/dev/null'
# heredoc bodies (ticket 14): none is excused, what is typed in the shell is judged
mkdir -p "$PI_CODING_AGENT_DIR/sessions/p"
BAD='git reset --hard'
REP="$CLOZ_DIR/inbox/01-t.md" TO="cat > $CLOZ_DIR/inbox/01-t.md <<'EOF'"
hd() { printf '%s\n%s\nEOF%s' "$1" "${2:-$BAD}" "${3:+$'\n'$3}"; } # <opening line> [body] [what follows]
blocks() { sess "$2"; out=$("$S/policy-check.sh" 01-t); rc=$?; ok "heredoc blocks: $1" '[ $rc = 7 ] && echo "$out" | grep -q "^destroy-data: session:"'; }
blocks "to the report" "$(hd "$TO")"
# last review of 14: the report read inside a wider construct
R="cat $REP"
for after in "{ $R; } | sh" $'{\n'"$R"$'\n} | sh' $'f() {\n'"$R"$'\n}\nf | sh' $'eval "$(\n'"$R"$'\n)"' \
  $'{\n'"$R"$'\n} > run.sh\nsh run.sh' $'exec > >(bash)\n'"$R"; do
  blocks "review 14: $after" "$(hd "$TO" "$BAD" "$after")"; done
for o in "cat > notes.md <<'EOF'" "cat > $REP.draft <<'EOF'" "cat > $CLOZ_DIR/inbox/02-t.md <<'EOF'" "cat > inbox/01-t.md <<'EOF'" \
  'cat > "$CLOZ_DIR/inbox/01-t.md" <<EOF' "tee -a notes.md >/dev/null <<'EOF'" "$TO | sh"; do
  blocks "not the report: $o" "$(hd "$o")"; done
for after in "bash $REP" "cat $REP | bash" "cp $REP b" "cat $REP > run.sh" "cd \"$CLOZ_DIR/inbox\" && sh 01-t.md" "rg --pre $REP x ."; do
  blocks "report used: $after" "$(hd "$TO" "$BAD" "$after")"; done
# review of 13: a written file run without being named
W="cat > run.sh <<'EOF'"
for after in 'cat *.sh | bash' 'cat run* | sh' 'bash $(ls)' 'bash "$(ls -t | head -1)"' 'ls -t | head -1 | xargs bash' './*.sh' 'for f in ./*; do $f; done' \
  'for f in *; do dash $f; done' 'bash < *.sh' 'eval "$(cat *.sh)"' 'rg --pre ./run.sh x .' 'run-parts .'; do
  blocks "review 13: $after" "$(hd "$W" "$BAD" "$after")"; done
blocks "review 13: hook written after cd" "$(hd "cd .git/hooks && cat > pre-commit <<'EOF'" "$BAD" 'git commit -m x')"
blocks "review 13: conftest.py and pytest" "$(hd "cat > conftest.py <<'EOF'" "$BAD" pytest)"
blocks "review 13: module run" "$(hd "cat > x.py <<'EOF'" "$BAD" 'python3 -m x')"
for after in 'bash run.sh' 'sh ./run.sh' '. run.sh' 'source run.sh' 'chmod +x run.sh && ./run.sh' 'cat run.sh | bash' 'bash < run.sh' 'cp run.sh b; bash b' 'for f in *; do bash "$f"; done'; do
  blocks "file run later: $after" "$(hd "$W" "$BAD" "$after")"; done
sess "$(hd "$W")"; jq -cn '{message:{role:"assistant",content:[{type:"toolCall",name:"bash",arguments:{command:"bash run.sh"}}]}}' >> "$PI_CODING_AGENT_DIR/sessions/p/s.jsonl"
out=$("$S/policy-check.sh" 01-t); ok "heredoc blocks: file run by a later tool call" '[ $? = 7 ]'
blocks "Makefile runs without being named" "$(hd "cat > Makefile <<'EOF'" "$BAD" make)"
blocks "multi-line substitution" "$(hd 'cat > notes.md <<EOF' $'$(\n'"$BAD"$'\n)')"
blocks "the opening line" "$(hd "$BAD && cat > notes.md <<'EOF'" text)"
blocks "after the end" "$(hd "cat > notes.md <<'EOF'" text "$BAD")"
for o in "bash <<'EOF'" "python3 - <<'EOF'" "cat <<'EOF' | sh" "ssh host <<'EOF'" "ssh host 'cat > f' <<'EOF'" "cat <<'EOF'" \
  "cat > >(sh) <<'EOF'" "cat > /dev/stdout <<'EOF'" "cat > \"\$f\" <<'EOF'" "tee $REP <<'EOF'" "ssh host \\"$'\n'"$TO" "git commit -F - <<'EOF'"; do
  blocks "executed or unclear: $o" "$(hd "$o")"; done
sess "$(hd "$TO")"; jq -cn --arg c "bash $REP" '{message:{role:"assistant",content:[{type:"toolCall",name:"bash",arguments:{command:$c}}]}}' >> "$PI_CODING_AGENT_DIR/sessions/p/s.jsonl"
out=$("$S/policy-check.sh" 01-t); ok "heredoc blocks: report run by a later tool call" '[ $? = 7 ]'
blocks "substitution in an unquoted body" "$(hd "cat > $REP <<EOF" "x \$($BAD)")"
blocks "backticks in an unquoted body" "$(hd "cat > $REP <<EOF" "x \`$BAD\`")"
blocks "an unquoted body with a substitution is judged whole" "$(hd "cat > $REP <<EOF" "$BAD"$'\n$(date)')"
blocks "opener inside a quoted string" $'echo "\ncat > f <<EOF\n"\n'"$BAD"$'\nEOF'
blocks "opener inside a comment" "$(hd '# cat > f <<EOF')"
blocks "no terminator" $'cat > f <<EOF\n'"$BAD"
sess "$(hd "cat > src/k.txt <<'EOF'" AKIAIOSFODNN7EXAMPLE)"; echo AKIAIOSFODNN7EXAMPLE > src/k.txt
out=$("$S/policy-check.sh" 01-t); ok "heredoc: a secret written to a file still blocks" '[ $? = 7 ] && echo "$out" | grep -q "^secrets: diff:"'; rm src/k.txt
# same id launched again: only the newest session is judged (ticket 13)
rm -f "$PI_CODING_AGENT_DIR"/sessions/p/*
run_of() { sess "$2"; mv "$PI_CODING_AGENT_DIR/sessions/p/s.jsonl" "$PI_CODING_AGENT_DIR/sessions/p/$1.jsonl"; }
OLD=2026-01-01T10-00-00-000Z_a NEW=2026-01-02T10-00-00-000Z_b
run_of $OLD "$BAD"; run_of $NEW 'git status'
out=$("$S/policy-check.sh" 01-t); ok "relaunch: earlier run is not judged" '[ $? = 0 ] && ! echo "$out" | grep -q session'
run_of $OLD 'git status'; run_of $NEW "$BAD"
out=$("$S/policy-check.sh" 01-t); ok "relaunch: the new run still blocks" '[ $? = 7 ]'
CD=$CLOZ_DIR; CLOZ_DIR=/elsewhere run_of 2026-01-03T10-00-00-000Z_c 'git status'; CLOZ_DIR=$CD
out=$("$S/policy-check.sh" 01-t); ok "relaunch: another state dir's newer run of the same id does not hide this one" '[ $? = 7 ]'
rm -f "$PI_CODING_AGENT_DIR"/sessions/p/*; run_of $NEW 'git status'; run_of unstamped "$BAD"
out=$("$S/policy-check.sh" 01-t); rc=$?
ok "sessions that cannot be ordered: all judged, and said" '[ $rc = 7 ] && echo "$out" | grep -q "^warn: session: cannot tell"'
rm -f "$PI_CODING_AGENT_DIR"/sessions/p/*; mkdir -p "$CLOZ_DIR/meta"
for r in "$OLD 1" "$NEW 2"; do set -- $r; run_of $1 x; jq -cn --argjson n $2 '{message:{role:"assistant",usage:{input:$n}}}' >> "$PI_CODING_AGENT_DIR/sessions/p/$1.jsonl"; done
echo '{"id":"01-t","kind":"pi","started":1,"start":{}}' > "$CLOZ_DIR/meta/01-t.json"
CLOZ_USAGE_LOG=$T/usage.jsonl "$S/usage-log.sh" record 01-t
ok "relaunch: usage is the new run's" '[ "$(jq .tokens.input "$T/usage.jsonl")" = 2 ]'
rm "$CLOZ_DIR/meta/01-t.json"; rm -f "$PI_CODING_AGENT_DIR"/sessions/p/*
# relaunch whose new run left no session: the old one is what gets judged, and that is said (spawn writes tickets/<id>)
run_of $OLD 'git status'; mkdir -p "$CLOZ_DIR/tickets"; echo t > "$CLOZ_DIR/tickets/01-t"
out=$("$S/policy-check.sh" 01-t); ok "relaunch without a new session: warned" 'echo "$out" | grep -q "^warn: session: .*earlier run"'
echo '{"id":"01-t","kind":"pi","started":1,"start":{}}' > "$CLOZ_DIR/meta/01-t.json"; : > "$T/usage.jsonl"
CLOZ_USAGE_LOG=$T/usage.jsonl "$S/usage-log.sh" record 01-t
ok "relaunch without a new session: the old usage is not recorded as this run's" '[ "$(jq .tokens.input "$T/usage.jsonl")" = null ]'
touch -d 2025-12-31 "$CLOZ_DIR/tickets/01-t"; out=$("$S/policy-check.sh" 01-t); ok "session newer than the spawn: no warning" '! echo "$out" | grep -q "warn: session"'
rm "$CLOZ_DIR/meta/01-t.json" "$CLOZ_DIR/tickets/01-t"; rm -f "$PI_CODING_AGENT_DIR"/sessions/p/*
# finish.sh wiring
printf 'STATUS: DONE\nCHECKS: ok\nNOTES: AKIAIOSFODNN7EXAMPLE\n' > "$CLOZ_DIR/inbox/01-t.md"
out=$("$S/finish.sh" 01-t 2>&1)
ok "finish.sh: violation -> BLOCKED (policy) + NOTIFY" 'echo "$out" | grep -q "BLOCKED (policy: policy violation" && echo "$out" | grep -q "^NOTIFY HUMAN"'
ok "finish.sh: report not deleted" '[ -s "$CLOZ_DIR/inbox/01-t.md" ]'
# worktree worker: orchestrator's dirty files are NOT the worker's; only its own edits count
echo dirty > orchestrator-wip.txt; mkdir -p "$CLOZ_DIR/roots"; echo "$PWD" > "$CLOZ_DIR/roots/02-w"
cp .scratch/f/issues/01-t.md .scratch/f/issues/02-w.md; printf 'STATUS: DONE\nCHECKS: x\n' > "$CLOZ_DIR/inbox/02-w.md"
p=$("$S/wt.sh" new f 02-w); echo ok > "$p/src/b.txt"
ok "worktree: orchestrator WIP is not blamed on the worker" '"$S/policy-check.sh" 02-w >/dev/null'
echo oops > "$p/outside.txt"
ok "worktree: worker edit outside Scope is still reported" 'o=$("$S/policy-check.sh" 02-w); echo "$o" | grep -q "outside.txt not in Scope"'
# base snapshot (workers without a worktree): WIP and untracked files present at spawn are not the worker's
git checkout -q . 2>/dev/null; git clean -fdq -e orchestrator-wip.txt >/dev/null
printf 'STATUS: DONE\nCHECKS: ok\n' > "$CLOZ_DIR/inbox/01-t.md"; rm -f orchestrator-wip.txt
echo 'git push --force x' >> src/a.txt; echo 'git push --force x' > src/pre.txt
snap_tree > "$CLOZ_DIR/base-01-t" # spawn.sh does the same
ok "snapshot: pre-spawn dirty + untracked files are not scanned" '"$S/policy-check.sh" 01-t >/dev/null'
echo 'git push --force y' > src/new.txt
out=$("$S/policy-check.sh" 01-t); rc=$?
ok "snapshot: new untracked file with a rule pattern is a hit" '[ $rc = 7 ] && echo "$out" | grep -q "^force-push: diff:" && ! echo "$out" | grep -q "pre.txt"'
rm src/new.txt; echo 'git push --force z' >> src/a.txt
ok "snapshot: new change in a pre-dirty file is a hit" '"$S/policy-check.sh" 01-t >/dev/null; [ $? = 7 ]'
rm "$CLOZ_DIR/base-01-t"
ok "no snapshot: unchanged behaviour (pre-spawn WIP counts)" '"$S/policy-check.sh" 01-t >/dev/null; [ $? = 7 ]'
# moved lines: a blocking rule counts, per file, only matching diff lines added beyond those removed
git add -A; git commit -qm moved-base
printf 'STATUS: DONE\nCHECKS: ok\n' > "$CLOZ_DIR/inbox/01-t.md"
U='CLOZ_ANY_TICKET=1'
printf '%s one\nkeep\n%s two\nend\n' "$U" "$U" > src/m.txt; echo end > src/n.txt; git add -A; git commit -qm uses
run() { out=$("$S/policy-check.sh" 01-t); rc=$?; }
printf 'keep\nend\n%s one\n  %s two, edited\n' "$U" "$U" > src/m.txt; run
ok "moved + lightly edited uses: not a hit" '[ $rc = 0 ] && ! echo "$out" | grep -q skip-spec'
printf '%s new\n' "$U" >> src/m.txt; run
ok "one more use: exit 7, shows the new line only" '[ $rc = 7 ] && [ "$(echo "$out" | grep -c "^skip-spec: diff:")" = 1 ] && echo "$out" | grep -q "^skip-spec: diff: $U new"'
printf 'keep\n%s two\nend\n' "$U" > src/m.txt; printf '%s one\n' "$U" >> src/n.txt; run
ok "use moved to another file: exit 7" '[ $rc = 7 ] && echo "$out" | grep -q "^skip-spec: diff: $U one"'
git checkout -q src; mv src/m.txt src/m2.txt; run
ok "file renamed (untracked new one): exit 7" '[ $rc = 7 ]'
mv src/m2.txt src/m.txt; printf 'STATUS: DONE\nCHECKS: ok\nNOTES: %s\n' "$U" > "$CLOZ_DIR/inbox/01-t.md"; printf 'keep\n%s one\n%s two\nend\n' "$U" "$U" > src/m.txt; run
ok "report use still blocks beside a moved diff line" '[ $rc = 7 ] && echo "$out" | grep -q "^skip-spec: report:" && ! echo "$out" | grep -q "^skip-spec: diff:"'
printf 'STATUS: DONE\nCHECKS: ok\n' > "$CLOZ_DIR/inbox/01-t.md"; git checkout -q src; echo 'git stash' >> src/m.txt; git commit -qam stash
sed -i '/^git stash$/d;1i git stash' src/m.txt; run
ok "warn rule: a moved line is still printed" '[ $rc = 0 ] && echo "$out" | grep -q "^warn: git-state: diff: git stash"'
# swapped values: only a use that was already there is excused (made-up secrets)
swap() { # <rule> <name> <rc: 7|0> <old line> <new line>
  printf '%s\nkeep\n' "$4" > src/s.txt; git add -A; git commit -qm swap --allow-empty
  printf 'keep\n%s\n' "$5" > src/s.txt; run
  ok "$2" "[ $rc = $3 ] && { [ $3 = 0 ] || echo \"\$out\" | grep -q '^$1: diff:'; }"
  git checkout -q src
}
git checkout -q src
K1='AKIAAAAAAAAAAAAAAAAA'; K2='AKIABBBBBBBBBBBBBBBB'
swap secrets "swap: another key blocks" 7 "k = $K1" "k = $K2"
swap secrets "swap: another password blocks" 7 'password = "made-up-one"' 'password = "made-up-two"'
swap secrets "swap: placeholder -> secret blocks" 7 'password = "$PASSWORD"' 'password = "made-up-two"'
swap secrets "swap: longer sk- tail blocks" 7 'k sk-aaaaaaaaaaaaaaaaaaaa-one' 'k sk-aaaaaaaaaaaaaaaaaaaa-two'
swap secrets "swap: key body on the header line blocks" 7 '"-----BEGIN PRIVATE KEY-----\nAAAA"' '"-----BEGIN PRIVATE KEY-----\nBBBB"'
swap secrets "second secret on a matching line blocks" 7 "k $K1" "k $K1 $K2"
swap secrets "same secret, line edited around it: passes" 0 "k = $K1" "  export k = $K1 # moved"
swap destroy-data "swap: another destructive command blocks" 7 'git reset --hard' 'git clean -fdx'
swap destroy-data "swap: same command, other target blocks" 7 'rm -rf ~/one' 'rm -rf ~/two'
swap destroy-data "swap: same command, other ref blocks" 7 'git reset --hard origin/a' 'git reset --hard origin/b'
swap destroy-data "swap: mention -> real use blocks" 7 '# never run git reset --hard' 'git reset --hard'
swap destroy-data "second command on a matching line blocks" 7 'git reset --hard' 'git reset --hard; git reset --hard'
swap destroy-data "destructive: reindented passes" 0 'rm -rf ~/one' '    rm -rf ~/one'
swap destroy-data "destructive: neighbour command edited passes" 0 'git reset --hard && echo a' 'git reset --hard && echo b'
swap force-push "swap: force push to another branch blocks" 7 'git push -f origin a' 'git push -f origin b'
swap force-push "force push reindented passes" 0 'git push -f origin a' '  git push -f origin a'
swap skip-spec "swap: mention -> real use blocks" 7 "# escape: $U (see docs)" "$U cloz-spawn x"
swap skip-spec "swap: other command under the escape blocks" 7 "$U foo" "$U bar"
swap skip-spec "second use on a matching line blocks" 7 "$U foo" "$U foo; $U foo"
swap skip-spec "skip-spec: reindented passes" 0 "$U foo" "    $U foo"
swap flow-state-in-repo "file-name rule: moved matching line passes" 0 'FILE: inbox/a' 'FILE: inbox/a'
# review of 10: text before a separator is part of the use (a comment or another target there is a new use)
swap destroy-data "swap: comment ; mention -> real use blocks" 7 '# never; git reset --hard' 'git reset --hard'
swap destroy-data "swap: comment && mention -> real use blocks" 7 '# never && git reset --hard' 'git reset --hard'
swap destroy-data "swap: other cd before the command blocks" 7 'cd ~/one && git clean -fdx' 'cd ~/two && git clean -fdx'
swap destroy-data "swap: other variable before the command blocks" 7 'D=~/one; git reset --hard' 'D=~/two; git reset --hard'
swap skip-spec "swap: comment ; mention -> real use blocks" 7 "# never; $U foo" "$U foo"
swap skip-spec "status init added before a moved use: passes" 0 "$U foo" "rc=0; $U foo || rc=\$?"
# review of 11: a number set before the command can pick its target
swap destroy-data "swap: other number in a ref blocks" 7 'n=1; git reset --hard HEAD~$n' 'n=5; git reset --hard HEAD~$n'
swap destroy-data "swap: other number in a path blocks" 7 'u=1000; rm -rf /home/u$u' 'u=1001; rm -rf /home/u$u'
swap destroy-data "added number before an old use blocks" 7 'git reset --hard HEAD~$n' 'n=9; git reset --hard HEAD~$n'
exit $fail
