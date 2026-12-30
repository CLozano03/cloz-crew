#!/usr/bin/env bash
# dream.sh: collect groups repeated tool errors; approve rejects bad patches. Run: bash tests/dream.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; fail=0
ck() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 ($2 != $3)"; fail=1; fi; }
export CLOZ_HOME=$T/home PI_CODING_AGENT_DIR=$T/pi; unset CLOZ_ORCH_DIR CLOZ_DIR
cd "$T" && git init -q r && cd r && R=$(pwd -P)
sd="$T/pi/sessions/--$(printf %s "${R#/}" | tr / -)--"; mkdir -p "$sd"
for n in 1 2; do echo '{"message":{"role":"toolResult","toolName":"bash","isError":true,"content":[{"text":"boom: no such file"}]}}' > "$sd/s$n.jsonl"; done
out=$("$S/dream.sh" collect 7); ck "counts repeats" "$(grep -c -- '- 2× bash: boom' "$out")" 1
echo hi > f; git add f; git -c user.email=a@b -c user.name=n commit -qm i
echo "garbage" > bad.patch; "$S/dream.sh" approve bad.patch >/dev/null 2>&1; ck "bad patch rejected" "$?" 1
"$S/dream.sh" due; ck "due when never ran" "$?" 0
mkdir -p "$(. "$S/lib.sh" >/dev/null; echo "$CLOZ_DIR")/dream"; touch "$(. "$S/lib.sh" >/dev/null; echo "$CLOZ_DIR")/dream/last"; "$S/dream.sh" due; ck "not due after stamp" "$?" 1
# corrections are collected from user messages
echo '{"message":{"role":"user","content":[{"text":"no, usa cloz-spawn"}]}}' > "$sd/s3.jsonl"
ck "collects corrections" "$(grep -c 'no, usa cloz-spawn' "$("$S/dream.sh" collect 7)")" 1
# run: fake worker writes a patch -> pending in log, stamp set; second run is not due
D=$(. "$S/lib.sh" >/dev/null; echo "$CLOZ_DIR")/dream; rm -f "$D/last"
cat > "$T/fakepi" <<'F'
#!/bin/sh
printf -- '--- a/f\n+++ b/f\n@@ -1 +1 @@\n-hi\n+hello\n' > "$DREAM_PATCH"
F
chmod +x "$T/fakepi"; export PI_CMD="$T/fakepi" DREAM_PATCH="$D/proposal.patch"
"$S/dream.sh" run >/dev/null 2>&1; ck "run logs pending" "$(cut -f2 "$D/log.tsv" | tail -1)" pending
ck "timer brief forbids an inbox report" "$(grep -c 'Write NO report file' "$D/brief.md"),$(grep -c 'STATUS: DONE' "$D/brief.md")" 1,0
ck "run stamps last" "$(test -e "$D/last" && echo y)" y
"$S/dream.sh" run >/dev/null 2>&1; ck "run skips when not due" "$(wc -l < "$D/log.tsv")" 1
# AGENTS.md cap: a patch that grows it past AGENTS_MAX is rejected
seq 3 > AGENTS.md; git add AGENTS.md; git -c user.email=a@b -c user.name=n commit -qm a; seq 3 > AGENTS.md; echo x >> AGENTS.md; git diff > "$T/cap.patch"; git checkout -q AGENTS.md
AGENTS_MAX=3 "$S/dream.sh" approve "$T/cap.patch" >/dev/null 2>&1; ck "AGENTS.md cap rejects growth" "$?" 1
# incremental: sessions are marked seen; due again but nothing new -> unchanged, no worker
ck "run marks sessions seen" "$(wc -l < "$D/seen.txt")" 3
rm -f "$D/last"; "$S/dream.sh" run >/dev/null 2>&1; ck "run skips unchanged digest" "$(cut -f2 "$D/log.tsv" | tail -1)" unchanged
printf '#!/bin/sh\necho boom; exit 1\n' > "$T/badpi"; chmod +x "$T/badpi"
DREAM_FORCE=1 PI_CMD="$T/badpi" "$S/dream.sh" run >/dev/null 2>&1; ck "failed run keeps its output" "$?,$(cat "$(tail -1 "$D/log.tsv" | cut -f3)")" 1,boom
# cloz-start: a due dream points to the timer install steps, never to a spawn command
rm -f "$D/last"; out=$(HERDR_ENV= "$S/start.sh" 2>&1 | sed -n '/^== Dream/,/^== Timers/p')
ck "start says dream due" "$(grep -c 'DREAM DUE' <<<"$out")" 1
ck "start points to timer install" "$(grep -c 'docs/DREAMING.md.*Instalar el timer' <<<"$out")" 1
ck "start has no spawn command" "$(grep -c 'spawn' <<<"$out")" 0
# memory lives outside the repo, the same dir from the main checkout and from a worker worktree
M=$("$S/dream.sh" memory); git worktree add -q "$T/wt" 2>/dev/null
ck "memory under CLOZ_HOME, not in the repo" "$(case $M in "$CLOZ_HOME"/r-*/agent-memory) echo y;; esac)" y
ck "worktree reads the same memory" "$(cd "$T/wt" && "$S/dream.sh" memory)" "$M"
# apply: repo and memory together, or nothing
cat > "$T/m.patch" <<'P'
--- a/f
+++ b/f
@@ -1 +1 @@
-hi
+hello
--- /dev/null
+++ b/agent-memory/fact.md
@@ -0,0 +1 @@
+a fact
P
sed 's/^-hi$/-nope/' "$T/m.patch" > "$T/half.patch"
"$S/dream.sh" apply "$T/half.patch" >/dev/null 2>&1; ck "failing repo hunk: memory untouched" "$?,$(ls "$M")" 1,INDEX.md
"$S/dream.sh" apply "$T/m.patch" >/dev/null 2>&1; ck "apply writes both" "$(cat f),$(cat "$M/fact.md")" "hello,a fact"
git checkout -q f; rm "$M/fact.md"
# answering apply in the inbox applies it, from any directory; if it cannot, the decision stays open
id=$("$S/dream.sh" approve "$T/m.patch"); echo nope > f
(cd "$T" && "$S/decide.sh" answer "$id" apply >/dev/null 2>&1); ck "failed apply keeps the decision open" "$?,$(ls "$CLOZ_HOME/decisions/$id.md" | wc -l),$(ls "$M")" 1,1,INDEX.md
git checkout -q f; (cd "$T" && "$S/decide.sh" answer "$id" apply >/dev/null 2>&1)
ck "answering apply writes both and closes" "$?,$(cat f),$(cat "$M/fact.md"),$(ls "$CLOZ_HOME/decisions/done/$id.md" | wc -l)" "0,hello,a fact,1"
git checkout -q f
printf -- '--- a/f\n+++ b/f\n@@ -1 +1 @@\n-hi\n+yo\n--- /dev/null\n+++ b/memory/old.md\n@@ -0,0 +1 @@\n+x\n' > "$T/old.patch"
for c in approve apply; do o=$("$S/dream.sh" $c "$T/old.patch" 2>&1); ck "old format: $c fails clearly, nothing applied" "$?,$(grep -c 'old proposal format' <<<"$o"),$(cat f),$(ls memory 2>/dev/null)" 1,1,hi,; done
exit $fail
