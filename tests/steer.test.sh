#!/usr/bin/env bash
# Tests for send.sh mailbox routing (cloz-send). Isolated CLOZ_HOME; herdr is mocked. Run: tests/steer.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home; mkdir -p "$CLOZ_HOME" "$T/bin"; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
printf '#!/bin/sh\necho "$@" >> "%s/herdr.log"\n' "$T" > "$T/bin/herdr"; chmod +x "$T/bin/herdr"; export PATH=$T/bin:$PATH
cd "$T" && git init -q repo && cd repo; . "$S/lib.sh"; unset CLOZ_DIR_X
D=$CLOZ_DIR/steer/w1
# no mailbox -> fallback
out=$("$S/send.sh" w1 "hello" 2>&1)
ok "no mailbox -> herdr prompt" 'grep -q "agent prompt w1 \[from orchestrator\] hello" "$T/herdr.log"'
ok "no mailbox -> nothing queued" '[ ! -d "$D" ]'
: > "$T/herdr.log"; "$S/send.sh" --now w1 "x" 2>"$T/err"
ok "--now fallback warns and sends plain" 'grep -q "unsupported" "$T/err" && grep -q "agent prompt w1" "$T/herdr.log"'
# fresh alive -> mailbox
mkdir -p "$D"; touch "$D/.alive"; : > "$T/herdr.log"
out=$("$S/send.sh" w1 "steer me")
f=$(ls "$D" | grep -v '^\.' | head -1)
ok "fresh alive -> queued, no herdr" '[ ! -s "$T/herdr.log" ] && echo "$out" | grep -q "^queued $f$"'
ok "default mode is steer, name <ms>-steer.md" 'echo "$f" | grep -Eq "^[0-9]{13}-steer\.md$"'
ok "body has [from] prefix" 'grep -q "^\[from orchestrator\] steer me$" "$D/$f"'
ok "no tmp files left (atomic)" '[ -z "$(ls -A "$D" | grep "\.tmp$")" ]'
"$S/send.sh" --now w1 "stop" >/dev/null; "$S/send.sh" --after w1 "later" >/dev/null
ok "modes parsed" 'ls "$D" | grep -q -- "-now\.md$" && ls "$D" | grep -q -- "-after\.md$"'
ok "ordering by name = by time" '[ "$(ls "$D" | grep -v "^\." | sort | head -1)" = "$f" ]'
ok "HERDR_AGENT_NAME sender prefix" 'HERDR_AGENT_NAME=w9 "$S/send.sh" w1 hi >/dev/null; grep -lq "^\[from w9\] hi" "$D"/*.md'
# stale alive -> fallback
touch -d '1 minute ago' "$D/.alive"; : > "$T/herdr.log"; "$S/send.sh" w1 "stale" >/dev/null
ok "stale alive -> fallback" 'grep -q "agent prompt w1 .*stale" "$T/herdr.log"'
# multi-word message / usage
ok "usage error without message" '! "$S/send.sh" w1 2>/dev/null'
# done/ack contract as the extension does it (mv + .ack)
mkdir -p "$D/done"; mv "$D/$f" "$D/done/$f"; date +%s%3N > "$D/done/${f%.md}.ack"
ok "ack file sits next to done file" '[ -f "$D/done/$f" ] && [ -f "$D/done/${f%.md}.ack" ] && [ ! -e "$D/$f" ]'
# message log
M=$CLOZ_DIR/messages.jsonl
ok "log lines are valid json" 'jq -e . "$M" >/dev/null'
ok "fallback send: pending then read" '[ "$(jq -sr "map(select(.to==\"w1\" and .reason==\"hello\") | .status) | join(\",\")" "$M")" = pending,read ]'
ok "mailbox send: pending only, from/to/reason set" '[ "$(jq -sr "map(select(.reason==\"steer me\")) | map(.status+.from+.to+.kind) | join(\",\")" "$M")" = pendingorchestratorw1send ]'
ok "HERDR_AGENT_NAME is from" 'jq -se "map(select(.reason==\"hi\" and .from==\"w9\")) | length==1" "$M" >/dev/null'
ok "kinds are all send" '[ "$(jq -sr "map(.kind)|unique|join(\",\")" "$M")" = send ]'
# worker-mailbox.ts delivery appends a read line (extension run with a fake pi)
W=$T/w2; mkdir -p "$W/steer/w2"; printf '[from orchestrator] mailbox hi\n' > "$W/steer/w2/1-steer.md"
printf '[from human] decision d1 answered; read x\n' > "$W/steer/w2/2-steer.md"
cat > "$T/run.mjs" <<'J'
import ext from "$S/../pi/extensions/worker-mailbox.ts";
const h = {}; const pi = { on: (n, f) => (h[n] = f), sendUserMessage() {}, exec: async () => ({ code: 1, stdout: "" }) };
ext(pi); await h.session_start({}, { cwd: ".", abort() {}, isIdle: () => true });
await new Promise((r) => setTimeout(r, 2200)); await h.session_shutdown(); process.exit(0);
J
sed -i "s#\$S#$S#" "$T/run.mjs"
CLOZ_WORKER=1 CLOZ_WORKER_ID=w2 CLOZ_DIR=$W node "$T/run.mjs" 2>/dev/null
ok "extension logs read line: send" 'jq -se "map(select(.to==\"w2\" and .reason==\"mailbox hi\"))|.[0]|.status==\"read\" and .kind==\"send\" and .from==\"orchestrator\"" "$W/messages.jsonl" >/dev/null'
ok "extension logs read line: decision with ref" 'jq -se "map(select(.ref==\"d1\"))|.[0]|.status==\"read\" and .kind==\"decision\" and .from==\"human\"" "$W/messages.jsonl" >/dev/null'
exit $fail
