#!/usr/bin/env bash
# dream.sh: collect groups repeated tool errors; approve rejects bad patches. Run: bash tests/dream.test.sh
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; fail=0
ck() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 ($2 != $3)"; fail=1; fi; }
export CLOZ_HOME=$T/home PI_CODING_AGENT_DIR=$T/pi; unset CLOZ_ORCH_DIR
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
# cloz-start: a due dream points to the timer install steps, never to a spawn command
rm -f "$D/last"; out=$(HERDR_ENV= "$S/start.sh" 2>&1 | sed -n '/^== Dream/,/^== Timers/p')
ck "start says dream due" "$(grep -c 'DREAM DUE' <<<"$out")" 1
ck "start points to timer install" "$(grep -c 'docs/DREAMING.md.*Instalar el timer' <<<"$out")" 1
ck "start has no spawn command" "$(grep -c 'spawn' <<<"$out")" 0
exit $fail
