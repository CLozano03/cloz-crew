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
exit $fail
