#!/usr/bin/env bash
# Tests for the tutorial sandbox (scripts/tutorial.sh). No herdr, never touches real state. Run: tests/tutorial.test.sh
set -uo pipefail
. "$(dirname "$0")/env.sh"
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_TUTORIAL_DIR=$T/sb CLOZ_TUTORIAL_PROGRESS=$T/progress; unset HERDR_ENV CLOZ_ORCH_DIR; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
tu() { "$S/tutorial.sh" "$@"; }
ok "run before setup refuses"               '! tu run true 2>/dev/null'
tu setup >/dev/null
ok "setup creates 3 valid tickets"          'tu run "cloz-ticket-check .scratch/demo/issues" >/dev/null 2>&1'
out=$(tu run "$S/status.sh")
ok "fresh status: 0/3, 01 ready"            'echo "$out" | grep -q "0/3 listos" && echo "$out" | grep -q "lanzar 01"'
tu scenario done 01 >/dev/null; out=$(tu run "$S/status.sh")
ok "done 01 frees 02"                       'echo "$out" | grep -q "1/3 listos" && echo "$out" | grep -q "lanzar 02"'
tu scenario fail 02 >/dev/null; out=$(tu run "$S/status.sh")
ok "fail 02 asks the human"                 'echo "$out" | grep -q "^Necesito de ti: .*fallidos 02"'
tu scenario decision >/dev/null; out=$(tu run "$S/status.sh")
ok "decision shows urgent"                  'echo "$out" | grep -q "1 urgente"'
tu scenario bad-ticket >/dev/null
ok "bad-ticket fails the gate (6)"          'tu run "cloz-ticket-check .scratch/demo/issues" >/dev/null 2>&1; [ $? = 6 ]'
tu scenario fix-ticket >/dev/null
ok "fix-ticket passes the gate again"       'tu run "cloz-ticket-check .scratch/demo/issues" >/dev/null 2>&1'
tu scenario reset >/dev/null; out=$(tu run "$S/status.sh")
ok "reset clears reports and decisions"     'echo "$out" | grep -q "0/3 listos" && ! echo "$out" | grep -q "^Necesito"'
ok "unknown ticket number rejected"         '! tu scenario done 09 2>/dev/null'
ok "run never sees HERDR_ENV"               '[ "$(HERDR_ENV=1 tu run "echo [\$HERDR_ENV]")" = "[]" ]'
ok "state stays inside the sandbox"         '[ -d "$CLOZ_TUTORIAL_DIR/home" ] && [ "$(tu run "echo \$CLOZ_HOME")" = "$CLOZ_TUTORIAL_DIR/home" ]'
# progress
ok "progress starts empty"                  '[ "$(tu progress | tr "\n" " ")" = "lesson= missed= " ]'
tu progress set 3 >/dev/null; tu progress miss gate >/dev/null; tu progress miss gate >/dev/null; tu progress miss status >/dev/null
ok "progress remembers lesson and dedups misses" '[ "$(tu progress | tr "\n" " ")" = "lesson=3 missed=gate,status " ]'
ok "progress set rejects non-numbers"       '! tu progress set abc 2>/dev/null'
tu progress reset >/dev/null
ok "progress reset"                         '[ "$(tu progress | tr "\n" " ")" = "lesson= missed= " ]'
# safety
ok "clean removes the sandbox"              'tu clean >/dev/null && [ ! -d "$CLOZ_TUTORIAL_DIR" ]'
mkdir -p "$T/precious"; echo x > "$T/precious/f"
ok "setup refuses a dir that is not a sandbox" '! CLOZ_TUTORIAL_DIR=$T/precious tu setup 2>/dev/null && [ -f "$T/precious/f" ]'
ok "clean ignores a dir that is not a sandbox" 'CLOZ_TUTORIAL_DIR=$T/precious tu clean >/dev/null && [ -f "$T/precious/f" ]'
exit $fail
