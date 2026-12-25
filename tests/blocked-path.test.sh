#!/usr/bin/env bash
# End to end (herdr mocked): worker BLOCKED -> decision filed -> await surfaces the form payload -> answer reaches the worker's mailbox -> DONE report.
# Isolated CLOZ_HOME. Run: tests/blocked-path.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
unset CLOZ_PUSH CLOZ_ORCH_DIR CLOZ_DIR
export CLOZ_HOME=$T/home CLOZ_SPAWN_CMD=/bin/true CLOZ_TIMEOUT=6; mkdir -p "$CLOZ_HOME" "$T/bin"; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
# herdr mock: the agent is always listed as blocked; every call is logged.
printf '#!/bin/sh\necho "$@" >> "%s/herdr.log"\n[ "$1 $2" = "agent get" ] && echo "{\\"agent_status\\":\\"blocked\\",\\"pane_id\\":\\"p1\\"}"\nexit 0\n' "$T" > "$T/bin/herdr"; chmod +x "$T/bin/herdr"; export PATH=$T/bin:$PATH
cd "$T" && git init -q repo && cd repo; . "$S/lib.sh"
mkdir -p "$CLOZ_DIR/steer/w1"; touch "$CLOZ_DIR/steer/w1/.alive" # live pi worker with a mailbox
# 1. worker asks the human
id=$("$S/decide.sh" new --from w1 --title "Which adapter?" --ctx "two candidates" --opt "A: sqlite" --opt "B: postgres" --rec A)
ok "decision filed as open" 'grep -q "^status: open" "$CLOZ_HOME/decisions/$id.md"'
# 2. orchestrator side: await sees BLOCKED and gets a ready-made form
out=$("$S/await.sh" w1 2>&1)
ok "await reports BLOCKED + NOTIFY" 'echo "$out" | grep -q "^w1: BLOCKED" && echo "$out" | grep -q "^NOTIFY HUMAN: Worker w1 is BLOCKED"'
ok "await prints the pending decision payload" 'echo "$out" | grep "^{" | jq -e ".questions[0].question==\"Which adapter?\" and .questions[0].options[0].label==\"A (Recommended)\"" >/dev/null'
# 3. human answers; the worker is told through its mailbox
"$S/decide.sh" answer "$id" "A" >/dev/null
ok "answer moves the decision to done/ with the text" 'grep -q "^answer: A" "$CLOZ_HOME/decisions/done/$id.md" && [ ! -e "$CLOZ_HOME/decisions/$id.md" ]'
m=$(ls "$CLOZ_DIR/steer/w1" | grep -v '^\.' | head -1)
ok "worker mailbox got 'decision <id> answered'" '[ -n "$m" ] && grep -q "decision $id answered" "$CLOZ_DIR/steer/w1/$m"'
ok "no pending decisions left" '[ "$("$S/decide.sh" list --no-sweep | head -1)" = none ]'
# 4. worker resumes and finishes
printf 'STATUS: DONE\nCHECKS: tests → pass\n' > "$CLOZ_DIR/inbox/w1.md"
ok "final report delivered, no NOTIFY" 'o=$("$S/await.sh" w1 2>&1); echo "$o" | grep -q "^STATUS: DONE" && ! echo "$o" | grep -q NOTIFY'
exit $fail
