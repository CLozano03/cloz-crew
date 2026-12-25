#!/usr/bin/env bash
# lib/alert.sh: phone/desktop ping on needs-you events. curl and herdr are stubs. Run: tests/alert.test.sh
set -uo pipefail
R=$(cd "$(dirname "$0")/.." && pwd); S=$R/scripts; . "$R/tests/env.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HOME=$T CLOZ_HOME=$T/home; mkdir -p "$CLOZ_HOME" "$T/bin"; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
# one line per call in <name>.n; one line per argument in <name>
for c in curl herdr; do
  printf '#!/bin/sh\n[ "$1" = agent ] && exit 1\necho >> "%s/%s.n"; printf "%%s\\n" "$@" >> "%s/%s"\necho noise; echo noise >&2; sleep ${STUB_SLEEP:-0}; exit ${STUB_RC:-0}\n' "$T" $c "$T" $c > "$T/bin/$c"; chmod +x "$T/bin/$c"
done
export PATH=$T/bin:$PATH
cd "$T" && git init -q repo && cd repo; . "$S/lib.sh"
sent() { cat "$T/$1.n" 2>/dev/null | wc -l; }
reset() { rm -f "$T"/curl "$T"/curl.n "$T"/herdr "$T"/herdr.n; }
new() { "$S/decide.sh" new --from w2 --title "$1" --ctx SECRETCTX --why SECRETWHY --example SECRETEX --opt "A: SECRETOPT" --opt "B: y"; }
report() { printf 'STATUS: FAIL\nNOTES: SECRETREPORT\n' > "$CLOZ_DIR/inbox/$1.md"; "$S/finish.sh" "$1"; }
queued() { "$S/queue.sh" add "$root" implement tdd q1 "$S/lib.sh" 'QUOTA BLOCK: test' >/dev/null; reset; timeout 20 "$S/await.sh" q1; }

notify_human "Worker w1 is BLOCKED" SECRETCTX "a: b" >/dev/null; new t >/dev/null; report f0 >/dev/null 2>&1
ok "nothing set: nothing sent" '[ $(sent curl) = 0 ] && [ $(sent herdr) = 0 ]'

export CLOZ_PUSH_URL=http://x/topic CLOZ_PUSH_DESKTOP=1
reset; notify_human "Worker w1 is BLOCKED" SECRETCTX "a: SECRETOPT" >/dev/null
ok "shell NOTIFY HUMAN: one alert with the title, URL wins over desktop" '[ $(sent curl) = 1 ] && [ $(sent herdr) = 0 ] && grep -qx "Title: Worker w1 is BLOCKED" "$T/curl" && grep -qx http://x/topic "$T/curl" && ! grep -q SECRET "$T/curl"'
reset; id=$(new "Pick DB")
ok "new decision: one alert with title and id, no bodies" '[ $(sent curl) = 1 ] && grep -qx "Title: Pick DB" "$T/curl" && grep -q "$id" "$T/curl" && ! grep -q SECRET "$T/curl"'
reset; report f1 >/dev/null 2>&1
ok "TypeScript NOTIFY HUMAN: one alert, no report text" '[ $(sent curl) = 1 ] && grep -qx "Title: Worker f1 reported FAIL" "$T/curl" && ! grep -q SECRET "$T/curl"'
o=$(queued 2>/dev/null)
ok "QUEUED from await: notice, no alert" 'echo "$o" | grep -q "^NOTIFY HUMAN: Worker q1 is QUEUED" && [ $(sent curl) = 0 ]'
reset; new $'a\r\nPriority: 5' >/dev/null
ok "newlines cannot add headers" '[ $(sent curl) = 1 ] && ! grep -q "^Priority" "$T/curl"'

unset CLOZ_PUSH_URL
reset; new "--sound" >/dev/null
ok "desktop: a leading - is not an option" '[ $(sent herdr) = 1 ] && [ $(sent curl) = 0 ] && grep -qx " --sound" "$T/herdr" && ! grep -qx -- --sound "$T/herdr" && ! grep -q SECRET "$T/herdr"'

run() { notify_human t c "a: b" 2>&1; echo "rc $?"; report "$1" 2>&1; echo "rc $?"; new t >"$T/id" 2>"$T/err"; echo "rc $?"; cat "$T/err"; }
plain=$(CLOZ_PUSH_DESKTOP= run x1)
for tool in herdr curl; do
  [ $tool = curl ] && export CLOZ_PUSH_URL=http://x/topic
  got=$(STUB_RC=22 run x1$tool | sed "s/x1$tool/x1/g")
  ok "failing $tool: same output and exit codes" '[ "$got" = "$plain" ]'
  t0=$SECONDS; got=$(STUB_SLEEP=30 run x2$tool | sed "s/x2$tool/x1/g"); t=$((SECONDS-t0))
  ok "hanging $tool: same output, a few seconds per alert (${t}s for 3)" '[ "$got" = "$plain" ] && [ $t -le 15 ]'
done

loud=$(cd "$R/tests" && grep -LE 'env\.sh"|\.setup\.sh"|unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP' *.test.sh *.setup.sh)
ok "no test inherits the developer's alert variables: ${loud//$'\n'/ }" '[ -z "$loud" ]'
exit $fail
