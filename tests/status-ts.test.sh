#!/usr/bin/env bash
# cloz-status on Node: broken state files do not break the output, clear error on an old Node. Run: tests/status-ts.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
unset CLOZ_DIR CLOZ_ORCH_DIR HERDR_ENV; export CLOZ_HOME=$T/home; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cd "$T" && git init -q repo && cd repo
. "$S/lib.sh"; set +e
I=.scratch/f/issues; mkdir -p "$I" "$CLOZ_DIR"/{log,tickets,panes} "$CLOZ_HOME"/{queue,decisions}
: > "$I/01-empty.md"; printf '\0\377junk\n**Blocked by:**' > "$I/02-junk.md"
: > "$CLOZ_DIR/inbox/01-empty.md"; printf '\0\377' > "$CLOZ_DIR/inbox/02-junk.md"; mkdir "$CLOZ_DIR/inbox/01.md"
: > "$CLOZ_DIR/log/02-junk.log"; : > "$CLOZ_DIR/tickets/02"; echo p > "$CLOZ_DIR/panes/02"
: > "$CLOZ_HOME/queue/a.json"; echo '{bad' > "$CLOZ_HOME/queue/b.json"; echo null > "$CLOZ_HOME/queue/c.json"
: > "$CLOZ_HOME/decisions/empty.md"; printf '\0\377' > "$CLOZ_HOME/decisions/junk.md"
out=$("$S/status.sh" "$I" 2>"$T/err"); rc=$?
ok "broken state files: summary, exit 0, quiet" '[ $rc = 0 ] && [[ $out == "Estado: 0/2 listos · 1 en curso (02)"* ]] && [ ! -s "$T/err" ]'
ok "broken state files: --json and --detail" '"$S/status.sh" "$I" --json | jq -e ".total==2" >/dev/null && "$S/status.sh" "$I" --detail >/dev/null'
echo 'Object.defineProperty(process.features, "typescript", { value: undefined })' > "$T/old.cjs"
out=$(NODE_OPTIONS="--require $T/old.cjs" "$S/status.sh" "$I" 2>&1); rc=$?
ok "old Node: clear error, exit 1" '[ $rc = 1 ] && [[ $out == *"Node 22.18"* ]]'
exit $fail
