#!/usr/bin/env bash
# Tests for finish.sh (shared by cloz-await and the crew-inbox push extension). Isolated CLOZ_HOME; no herdr needed.
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home; mkdir -p "$CLOZ_HOME"; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cd "$T" && git init -q repo && cd repo; . "$S/lib.sh"
# spawn stubbed for the WHOLE file (else DONE reports launch real review workers that never close): CLOZ_SPAWN_CMD appends its args to $T/spawns)
cat > "$T/spawn-stub" <<'H'
#!/usr/bin/env bash
echo "$*" >> "$SPAWNS"
H
chmod +x "$T/spawn-stub"; export CLOZ_SPAWN_CMD=$T/spawn-stub SPAWNS=$T/spawns; : > "$SPAWNS"
printf 'STATUS: DONE\nCHECKS: tests → pass\nNOTES: ok\n' > "$CLOZ_DIR/inbox/d1.md"
out=$("$S/finish.sh" d1 2>&1)
ok "prints the report" 'echo "$out" | grep -q "^STATUS: DONE"'
ok "no NOTIFY on DONE" '! echo "$out" | grep -q NOTIFY'
ok "second call is silent (idempotent)" '[ -z "$("$S/finish.sh" d1 2>&1)" ]'
sleep 1; printf 'STATUS: FAIL\nNOTES: again\n' > "$CLOZ_DIR/inbox/d1.md"
out=$("$S/finish.sh" d1 2>&1)
ok "changed report is delivered again" 'echo "$out" | grep -q "^NOTIFY HUMAN: Worker d1 reported FAIL"'
ok "missing report fails" '! "$S/finish.sh" nope 2>/dev/null'
ok "--dead prints NOTIFY + payload" 'o=$("$S/finish.sh" --dead x1 2>&1); echo "$o" | grep -q "^NOTIFY HUMAN: Worker x1 died" && echo "$o" | grep -q questions'
# --- report gate
printf 'STATUS: DONE\nNOTES: trust me\n' > "$CLOZ_DIR/inbox/g1.md"; out=$("$S/finish.sh" g1 2>&1)
ok "DONE without evidence -> BLOCKED (policy) + NOTIFY" 'echo "$out" | grep -q "^STATUS: BLOCKED (policy: DONE without evidence" && echo "$out" | grep -q "^NOTIFY HUMAN"'
printf 'CHANGED: x\n' > "$CLOZ_DIR/inbox/g2.md"; out=$("$S/finish.sh" g2 2>&1)
ok "report without STATUS -> BLOCKED (policy) + NOTIFY" 'echo "$out" | grep -q "^STATUS: BLOCKED (policy: missing or invalid STATUS" && echo "$out" | grep -q "^NOTIFY HUMAN"'
printf 'STATUS: DONE\nEVIDENCE: commit abc123\n' > "$CLOZ_DIR/inbox/g3.md"; out=$("$S/finish.sh" g3 2>&1)
ok "DONE with EVIDENCE passes silently" '! echo "$out" | grep -q "NOTIFY\|policy"'
printf 'STATUS: DONE' > "$CLOZ_DIR/inbox/g4.md"; out=$("$S/finish.sh" g4 2>&1)
ok "no trailing newline: BLOCKED still starts its own line" 'echo "$out" | grep -q "^STATUS: BLOCKED (policy"'
# --- --dead must not kill a live or just-started worker (stub herdr: alive = names listed in $STUB_ALIVE)
mkdir -p "$T/bin"; cat > "$T/bin/herdr" <<'H'
#!/usr/bin/env bash
[ "$1 $2" = "agent get" ] && grep -qxF "$3" <<<"${STUB_ALIVE:-}" && exit 0; exit 1
H
chmod +x "$T/bin/herdr"; export PATH="$T/bin:$PATH"; mkdir -p "$CLOZ_DIR/panes"
id=03-decide-escalation-log; echo p9 > "$CLOZ_DIR/panes/$id";
ok "live worker under its DERIVED name is not declared dead" 'o=$(STUB_ALIVE=t03-decide-escalation-log "$S/finish.sh" --dead $id 2>&1); [ -z "$o" ] && [ -f "$CLOZ_DIR/panes/$id" ]'
ok "freshly spawned (no agent yet) is not declared dead"      'o=$("$S/finish.sh" --dead $id 2>&1); [ -z "$o" ] && [ -f "$CLOZ_DIR/panes/$id" ]'
touch -d '5 minutes ago' "$CLOZ_DIR/panes/$id"
ok "old pane record and no agent IS dead: NOTIFY, record removed" 'o=$("$S/finish.sh" --dead $id 2>&1); echo "$o" | grep -q "^NOTIFY HUMAN: Worker $id died" && [ ! -f "$CLOZ_DIR/panes/$id" ]'
echo p9 > "$CLOZ_DIR/panes/t01"; touch -d '5 minutes ago' "$CLOZ_DIR/panes/t01"
ok "old-style id (t01) alive in herdr is alive even with an old record" 'o=$(STUB_ALIVE=t01 "$S/finish.sh" --dead t01 2>&1); [ -z "$o" ] && [ -f "$CLOZ_DIR/panes/t01" ]'
n() { wc -l < "$SPAWNS"; }
: > "$SPAWNS" # earlier DONE reports (d1, g3) also hit the stub
printf 'STATUS: DONE\nCOMMIT: abc123 did it\n' > "$CLOZ_DIR/inbox/r1.md"; "$S/finish.sh" r1 >/dev/null 2>&1
ok "DONE with evidence launches one review" '[ "$(n)" = 1 ] && grep -q "^review code-review r1-review $CLOZ_DIR/briefs/r1-review.md" "$SPAWNS"'
ok "brief says not to repeat the full suite or bench in CHECKS" 'grep -q "CHECKS already show the full test suite or the full bench, do not run it again" "$CLOZ_DIR/briefs/r1-review.md"'
ok "brief names the report and commit, outside the repo" 'grep -q "inbox/r1.md" "$CLOZ_DIR/briefs/r1-review.md" && grep -q "^COMMIT: abc123" "$CLOZ_DIR/briefs/r1-review.md"'
"$S/finish.sh" r1 >/dev/null 2>&1; ok "repeated finish launches once" '[ "$(n)" = 1 ]'
printf 'STATUS: DONE\nNOTES: trust me\n' > "$CLOZ_DIR/inbox/r2.md"; "$S/finish.sh" r2 >/dev/null 2>&1
ok "DONE without evidence launches none" '[ "$(n)" = 1 ]'
printf 'STATUS: DONE\nCHECKS: ok\n' > "$CLOZ_DIR/inbox/r3-review.md"; "$S/finish.sh" r3-review >/dev/null 2>&1
ok "a review's own DONE launches none" '[ "$(n)" = 1 ]'
ok "review OK writes one progress line, no decision" '[ "$(grep -c "SIGO review OK" "$CLOZ_DIR/log/r3.log")" = 1 ] && ! ls "$CLOZ_HOME"/state/cloz/decisions/*.md 2>/dev/null | grep -q .'
mkdir -p "$CLOZ_DIR/meta"; echo '{"id":"r4","profile":"review"}' > "$CLOZ_DIR/meta/r4.json"
printf 'STATUS: DONE\nCHECKS: ok\n' > "$CLOZ_DIR/inbox/r4.md"; "$S/finish.sh" r4 >/dev/null 2>&1
ok "a task with profile review launches none" '[ "$(n)" = 1 ]'
printf 'STATUS: DONE\nCHECKS: ok\n' > "$CLOZ_DIR/inbox/r5.md"; CLOZ_AUTO_REVIEW=0 "$S/finish.sh" r5 >/dev/null 2>&1
ok "CLOZ_AUTO_REVIEW=0 launches none" '[ "$(n)" = 1 ]'
printf 'STATUS: FAIL\nNOTES: bug in x\n' > "$CLOZ_DIR/inbox/r6-review.md"; out=$("$S/finish.sh" r6-review 2>&1)
ok "review FAIL creates a decision with the report path" 'grep -rq "inbox/r6-review.md" "$CLOZ_HOME/decisions" && ! echo "$out" | grep -q "^NOTIFY"'
export CLOZ_PROFILES_DIR=$T/uprof; mkdir -p "$CLOZ_PROFILES_DIR"
: > "$SPAWNS"
for p in tidy explore implement docs; do q=a-$p; echo "{\"id\":\"$q\",\"profile\":\"$p\"}" > "$CLOZ_DIR/meta/$q.json"
  printf 'STATUS: DONE\nCOMMIT: abc\n' > "$CLOZ_DIR/inbox/$q.md"; "$S/finish.sh" $q >/dev/null 2>&1; done
ok "AUTO_REVIEW=0 profiles (tidy, explore) launch none" '! grep -qE " a-(tidy|explore)-review " "$SPAWNS"'
ok "implement still launches a review" 'grep -q " a-implement-review " "$SPAWNS"'
ok "repo docs profile launches a review" 'grep -q " a-docs-review " "$SPAWNS"'
echo '{"id":"a-explore2","profile":"explore"}' > "$CLOZ_DIR/meta/a-explore2.json"; printf 'AUTO_REVIEW=1\n' > "$CLOZ_PROFILES_DIR/explore.conf"; : > "$SPAWNS"
printf 'STATUS: DONE\nCOMMIT: abc\n' > "$CLOZ_DIR/inbox/a-explore2.md"; "$S/finish.sh" a-explore2 >/dev/null 2>&1
ok "user profile AUTO_REVIEW=1 re-enables (explore)" 'grep -q " a-explore2-review " "$SPAWNS"'
rm "$CLOZ_PROFILES_DIR/explore.conf"
echo '{"id":"a-res","profile":"research"}' > "$CLOZ_DIR/meta/a-res.json"; printf 'STATUS: DONE\nCHECKS: ok\n' > "$CLOZ_DIR/inbox/a-res.md"
"$S/finish.sh" a-res >/dev/null 2>&1; ok "REVIEW= picks the reviewer (research)" 'grep -q "^research cloz-source-review a-res-review " "$SPAWNS"'; : > "$SPAWNS"
# --- policy: the scope note is printed and the DONE goes on to the merge; a credential blocks and only it is the reason
git config user.email t@t; git config user.name t
mkdir -p .scratch/f/issues src; printf 'Scope: src/\n' | tee .scratch/f/issues/w1.md > .scratch/f/issues/w2.md
echo x > src/a.txt; git add src && git commit -qm init
p=$("$S/wt.sh" new f w1); echo ok > "$p/other.txt"; git -C "$p" add -A; git -C "$p" commit -qm w1
printf 'STATUS: DONE\nCHECKS: ok\n' > "$CLOZ_DIR/inbox/w1.md"; out=$(CLOZ_AUTO_REVIEW=0 "$S/finish.sh" w1 2>&1)
ok "outside Scope: note printed, not blocked" 'echo "$out" | grep -q "^note: outside Scope of w1.md: other.txt" && ! echo "$out" | grep -q "BLOCKED\|NOTIFY"'
ok "outside Scope: merged" 'git cat-file -e feat/f:other.txt'
p=$("$S/wt.sh" new f w2); echo ok > "$p/more.txt"
echo 'k = AKIAIOSFODNN7EXAMPLE' >> "$p/more.txt"; printf 'STATUS: DONE\nCHECKS: ok\n' > "$CLOZ_DIR/inbox/w2.md"; out=$("$S/finish.sh" w2 2>&1)
why=$(echo "$out" | grep "^STATUS: BLOCKED (policy:")
ok "mixed: blocked, reason lists only the blocking hit" 'echo "$why" | grep -q "secrets:" && ! echo "$why" | grep -q "outside\|note:"'
ok "mixed: note still printed" 'echo "$out" | grep -q "^note: outside Scope of w2.md: more.txt"'
p=$("$S/wt.sh" new f w1b 2>/dev/null); cp .scratch/f/issues/w1.md .scratch/f/issues/w1b.md; echo ok > "$p/stray.txt"; : > "$T/brief"
printf '#!/bin/sh\ncat "$4" > %s\n' "$T/brief" > "$T/brief-spawn"; chmod +x "$T/brief-spawn"
printf 'STATUS: DONE\nCHECKS: ok\n' > "$CLOZ_DIR/inbox/w1b.md"; CLOZ_SPAWN_CMD=$T/brief-spawn "$S/finish.sh" w1b >/dev/null 2>&1
ok "review brief carries the scope note, once" '[ "$(grep -c "^note: outside Scope of w1b.md: stray.txt" "$T/brief")" = 1 ]'
# --- waived/<id> (written by spawn from the ticket's "**Review:** no (reason)"): DONE goes through without a review (never for a fix or work already briefed)
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t; git commit -qm init --allow-empty
I=.scratch/nr/issues; mkdir -p "$I" "$CLOZ_DIR/briefs" "$CLOZ_DIR/fixof" "$CLOZ_DIR/waived"
tk() { printf '# %s\n\n%s\n' "$1" "$2" > "$I/$1.md"; }
done_() { : > "$SPAWNS"; printf 'STATUS: DONE\nCHECKS: ok\n%s\n' "${2:-}" > "$CLOZ_DIR/inbox/$1.md"; out=$("$S/finish.sh" "$1" 2>&1); }
waive() { : > "$CLOZ_DIR/waived/$1"; }
waive 01-n; done_ 01-n
ok "waived at launch: DONE launches no review" '[ ! -s "$SPAWNS" ]'
waive 02; done_ 02
ok "short id waived at launch launches none" '[ ! -s "$SPAWNS" ]'
tk 03-n '**Review:** no (x)'; done_ 03-n
ok "a waiver added to the ticket after launch is reviewed" '[ -s "$SPAWNS" ]'
waive 04-n; echo 'Commit: x' > "$CLOZ_DIR/briefs/04-n-review.md"; done_ 04-n
ok "work already briefed for review is reviewed again" '[ -s "$SPAWNS" ]'
waive 05-n; echo 01-n > "$CLOZ_DIR/fixof/05-n"; done_ 05-n
ok "a fix of a failed review is reviewed" '[ -s "$SPAWNS" ]'
waive 06-n; p=$("$S/wt.sh" new nr 06-n); echo w > "$p/w.txt"; done_ 06-n
ok "Review: no in a worktree is merged on DONE" '[ ! -s "$SPAWNS" ] && git cat-file -e feat/nr:w.txt && [ ! -f "$CLOZ_DIR/wt/06-n.env" ]'
waive 07-n; p=$("$S/wt.sh" new nr 07-n); echo r > "$p/r.txt"; done_ 07-n 'RISK: a worker can skip its review'
ok "a RISK line overrides the waiver: reviewed, not merged, told to the reviewer" '[ -s "$SPAWNS" ] && ! git cat-file -e feat/nr:r.txt 2>/dev/null && grep -q "check it first: RISK: a worker can" "$CLOZ_DIR/briefs/07-n-review.md"'
waive 08-n; done_ 08-n 'RISK: none'
ok "RISK: none keeps the waiver" '[ ! -s "$SPAWNS" ]'
# --- a small ticket with a high-risk diff is reviewed despite its waiver; a risk check that cannot run too
mkdir -p .scratch/small-s/issues
small() {
  mkdir -p "$CLOZ_DIR/tickets"; printf '%s\n' "$PWD/.scratch/small-s/issues/$1.md" > "$CLOZ_DIR/tickets/$1"; waive "$1"; p=$("$S/wt.sh" new small-s "$1"); }
small 10-s; echo d > "$p/notes.md"; done_ 10-s
ok "small ticket, low-risk diff: the waiver holds" '[ ! -s "$SPAWNS" ]'
small 11-s; echo x > "$p/install.sh"; done_ 11-s
ok "small ticket, high-risk diff: reviewed despite Review: no" '[ -s "$SPAWNS" ] && ! git cat-file -e feat/small-s:install.sh 2>/dev/null'
mkdir -p "$CLOZ_DIR/tickets"; printf '%s\n' "$PWD/.scratch/small-s/issues/12-s.md" > "$CLOZ_DIR/tickets/12-s"; waive 12-s; done_ 12-s # no worktree, no snapshot
ok "small ticket, risk check cannot run: reviewed" '[ -s "$SPAWNS" ]'
exit $fail
