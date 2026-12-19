#!/usr/bin/env bash
# Tests for cloz-export (scripts/export.sh). Temp CLOZ_HOME with a fake secret. Run: tests/export.test.sh
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HOME=$T/h CLOZ_HOME=$T/home CLOZ_PROFILES_DIR=$T/prof CLOZ_PI_DIR=$T/pi; fail=0
mkdir -p "$CLOZ_HOME/decisions" "$CLOZ_HOME/proj-1" "$CLOZ_PROFILES_DIR" "$CLOZ_PI_DIR" "$HOME"
echo state > "$CLOZ_HOME/decisions/d.md"; echo SECRET > "$CLOZ_HOME/proj-1/jira-config.yml"
echo model=x > "$CLOZ_PROFILES_DIR/mine.conf"; echo '{"a":1}' > "$CLOZ_PI_DIR/settings.json"; echo SECRET > "$CLOZ_PI_DIR/auth.json"
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
out=$("$S/export.sh" "$T/out.tar" 2>&1); l=$(tar tf "$T/out.tar" 2>&1)
ok "tar has manifest, state, profile, settings" 'for p in manifest.json cloz_home/decisions/d.md profiles/mine.conf clozpi/settings.json; do echo "$l" | grep -q "$p" || exit 1; done'
ok "manifest has version, date, repos" 'tar xOf "$T/out.tar" ./manifest.json | jq -e ".version and .date and (.repos|type==\"array\")" >/dev/null'
ok "no jira-config or auth files" '! echo "$l" | grep -qE "jira-config|auth"'
ok "no secret content" '! tar xOf "$T/out.tar" | grep -q SECRET'
ok "output lists Jira + claude auth" 'echo "$out" | grep -qi jira && echo "$out" | grep -qi "claude"'
exit $fail
