#!/usr/bin/env bash
# pref.sh: appends dated lines to $CLOZ_DIR/prefs.md. Run: bash tests/pref.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; fail=0
ck() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 ($2 != $3)"; fail=1; fi; }
export CLOZ_HOME=$T/home; unset CLOZ_ORCH_DIR
cd "$T" && git init -q r && cd r; d=$(date +%F)
"$S/pref.sh" "no mocks — flaky" >/dev/null; f=$(. "$S/lib.sh" >/dev/null; echo "$CLOZ_DIR/prefs.md")
ck "creates file with dated line" "$(cat "$f")" "$d no mocks — flaky"
"$S/pref.sh" "second — why" >/dev/null; ck "appends" "$(wc -l < "$f")" 2
"$S/pref.sh" "" >/dev/null 2>&1; ck "empty exits non-zero" "$?" 2
"$S/pref.sh" >/dev/null 2>&1; ck "missing arg exits non-zero" "$?" 2
ck "nothing written on rejection" "$(wc -l < "$f")" 2
exit $fail
