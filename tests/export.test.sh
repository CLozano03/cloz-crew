#!/usr/bin/env bash
# Tests for cloz-export (scripts/export.sh). Temp CLOZ_HOME with a fake secret. Run: tests/export.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HOME=$T/h CLOZ_HOME=$T/home CLOZ_PROFILES_DIR=$T/prof CLOZ_PI_DIR=$T/pi; fail=0
mkdir -p "$CLOZ_HOME/decisions" "$CLOZ_HOME/proj-1" "$CLOZ_PROFILES_DIR" "$CLOZ_PI_DIR" "$HOME"
mkdir -p "$CLOZ_HOME/proj-1/agent-memory"; echo fact > "$CLOZ_HOME/proj-1/agent-memory/INDEX.md"
echo state > "$CLOZ_HOME/decisions/d.md"; echo SECRET > "$CLOZ_HOME/proj-1/jira-config.yml"
echo model=x > "$CLOZ_PROFILES_DIR/mine.conf"; echo '{"a":1}' > "$CLOZ_PI_DIR/settings.json"; echo SECRET > "$CLOZ_PI_DIR/auth.json"
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
out=$("$S/export.sh" "$T/out.tar" 2>&1); l=$(tar tf "$T/out.tar" 2>&1)
ok "tar has manifest, state, profile, settings" 'for p in manifest.json cloz_home/decisions/d.md profiles/mine.conf clozpi/settings.json; do echo "$l" | grep -q "$p" || exit 1; done'
ok "manifest has version, date, repos" 'tar xOf "$T/out.tar" ./manifest.json | jq -e ".version and .date and (.repos|type==\"array\")" >/dev/null'
ok "no jira-config or auth files" '! echo "$l" | grep -qE "jira-config|auth"'
ok "no secret content" '! tar xOf "$T/out.tar" | grep -q SECRET'
ok "output lists Jira + claude auth" 'echo "$out" | grep -qi jira && echo "$out" | grep -qi "claude"'
# import: manifest repos come from the exporting checkout; fake a project dir named for /old/proj
h() { printf %s "$1" | cksum | cut -d' ' -f1; }
mkdir -p "$CLOZ_HOME/proj-$(h /old/proj)/inbox" "$CLOZ_HOME/other-$(h /old/other)"; mkdir -p "$CLOZ_HOME/proj-$(h /old/proj)/agent-memory"; echo mem > "$CLOZ_HOME/proj-$(h /old/proj)/agent-memory/INDEX.md"; echo q > "$CLOZ_HOME/proj-$(h /old/proj)/queue"; echo m > "$CLOZ_HOME/proj-$(h /old/proj)/inbox/m.md"
"$S/export.sh" "$T/o2.tar" >/dev/null
# add the fake repos to the manifest
mkdir -p "$T/r"; tar -C "$T/r" -xf "$T/o2.tar"; echo '{"packages":["/old/proj/pi","npm:x"]}' > "$T/r/clozpi/settings.json"; jq '.repos+=["/old/proj","/old/other"]' "$T/r/manifest.json" > "$T/r/m" && mv "$T/r/m" "$T/r/manifest.json"; tar -C "$T/r" -cf "$T/o3.tar" .
N=$T/new; imp=$(CLOZ_PI_DIR=$T/pi2 CLOZ_HOME=$N "$S/import.sh" "$T/o3.tar" /old/proj=/new/place/proj 2>&1); rc=$?
D=$N/proj-$(h /new/place/proj)
ok "import renames dir with new-path hash, keeps files" '[ $rc = 0 ] && [ "$(cat $D/queue)" = q ] && [ -f $D/inbox/m.md ] && [ "$(cat $D/agent-memory/INDEX.md)" = mem ] && [ -f $N/decisions/d.md ] && [ ! -e $N/proj-$(h /old/proj) ]'
ok "import points clozpi at this checkout's pi package" '[ "$(jq -r ".packages|join(\" \")" "$T/pi2/settings.json")" = "$(dirname "$S")/pi npm:x" ]'
ok "unmapped project warned, not dropped" 'echo "$imp" | grep -qi "warn.*/old/other" && [ -d $N/other-$(h /old/other) ]'
ok "other manifest version fails" 'jq ".version=2" $T/r/manifest.json > $T/r/m && mv $T/r/m $T/r/manifest.json; tar -C $T/r -cf $T/o4.tar .; m=$(CLOZ_HOME=$T/n2 "$S/import.sh" $T/o4.tar 2>&1); [ $? != 0 ] && echo "$m" | grep -qi version'
exit $fail
