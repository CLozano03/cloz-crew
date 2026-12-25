#!/usr/bin/env bash
# cloz-serve: start, restart (same pane / pane gone), list, stop, unknown name. Stub `herdr`: a pane is a file holding
# "idle" or "busy". Run: tests/serve.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home HERDR_ENV=1 STUB_LOG=$T/herdr.log STUB_PANES=$T/panes; unset CLOZ_ORCH_DIR CLOZ_WORKSPACE; fail=0
mkdir -p "$CLOZ_HOME" "$STUB_PANES" "$T/bin"
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cat > "$T/bin/herdr" <<'S'
#!/usr/bin/env bash
echo "$*" >> "$STUB_LOG"
[ ! -f "$STUB_PANES.down" ] || { echo '{"error":{"code":"server_not_running","message":"down"}}' >&2; exit 1; }
new() { local n=$(($(ls "$STUB_PANES" | wc -l)+$(cat "$STUB_PANES.n" 2>/dev/null || echo 0)+1)); echo idle > "$STUB_PANES/p$n"; echo "p$n"; }
case "$1 $2" in
  "workspace list") echo '{"result":{"workspaces":[{"label":"repo","workspace_id":"w1"}]}}';;
  "tab list") if [ -f "$STUB_PANES.tab" ]; then echo '{"result":{"tabs":[{"workspace_id":"w1","label":"servers","tab_id":"t1"}]}}'; else echo '{"result":{"tabs":[]}}'; fi;;
  "tab create") touch "$STUB_PANES.tab"; new >/dev/null; echo '{"result":{"tab":{"tab_id":"t1"}}}';;
  "pane list") for f in "$STUB_PANES"/*; do [ -f "$f" ] && echo "{\"tab_id\":\"t1\",\"pane_id\":\"${f##*/}\"}"; done | jq -sc '{result:{panes:.}}';;
  "pane split") echo "{\"result\":{\"pane\":{\"pane_id\":\"$(new)\"}}}";;
  "pane get") [ -f "$STUB_PANES/$3" ] || { echo '{"error":{"code":"pane_not_found"}}' >&2; exit 1; };;
  "pane run") echo busy > "$STUB_PANES/$3";;
  "pane send-keys") [ ! -f "$STUB_PANES.dies" ] || touch "$STUB_PANES.unreadable"; [ -f "$STUB_PANES.stubborn" ] || echo idle > "$STUB_PANES/$3";;
  "pane process-info") [ ! -f "$STUB_PANES.unreadable" ] || exit 1; g=1; [ "$(cat "$STUB_PANES/$4")" = busy ] && g=2; echo "{\"result\":{\"process_info\":{\"shell_pid\":1,\"foreground_process_group_id\":$g}}}";;
  "pane close") rm -f "$STUB_PANES/$3";;
esac
S
chmod +x "$T/bin/herdr"; export PATH="$T/bin:$PATH"
cd "$T" && git init -q repo && cd repo && mkdir -p web
serve() { "$S/serve.sh" "$@" 2>&1; }

out=$(cd web && serve demo "npm run dev"); rc=$?
ok "start prints the pane"                  '[ $rc = 0 ] && [ "$out" = "demo p1" ]'
ok "runs the command from the current dir"  'grep -q "^pane run p1 cd $T/repo/web && bash -c npm\\\\ run\\\\ dev$" "$STUB_LOG"'
ok "in a servers tab, without focus"        'grep -q "^tab create --workspace w1 .*--label servers --no-focus" "$STUB_LOG"'
: > "$STUB_LOG"; out=$(serve demo npm start)
ok "same name restarts in the same pane"    '[ "$out" = "demo p1" ] && grep -q "^pane send-keys p1 ctrl+c" "$STUB_LOG" && grep -q "^pane run p1 .*npm\\\\ start" "$STUB_LOG"'
ok "restart opens no new pane"              '! grep -qE "^(pane split|tab create)" "$STUB_LOG"'
out=$(serve list)
ok "list shows name, pane, state, command"  'echo "$out" | grep -qE "^demo +p1 +running +npm start$"'
echo idle > "$STUB_PANES/p1"
ok "list shows a command that ended"        'grep -qE "^demo +p1 +stopped " <<<"$(serve list)"'
serve other sleep 9 >/dev/null; rm "$STUB_PANES/p1"; echo 9 > "$STUB_PANES.n"
ok "list shows a gone pane"                 'grep -qE "^demo +p1 +gone " <<<"$(serve list)"'
out=$(serve demo npm start)
ok "pane gone: restart opens another"       '[[ $out == "demo p"* ]] && [ "$out" != "demo p1" ]'
pane=${out#demo }; : > "$STUB_LOG"; touch "$STUB_PANES.stubborn"
out=$(CLOZ_SERVE_STOP_TRIES=2 serve demo npm start); rc=$?
ok "server ignoring ctrl+c: fails, not typed into it" '[ $rc != 0 ] && ! grep -q "^pane run" "$STUB_LOG"'
rm "$STUB_PANES.stubborn"
touch "$STUB_PANES.unreadable"; : > "$STUB_LOG"
out=$(serve demo npm start); rc=$?
ok "unreadable pane: fails with a clear message" '[ $rc != 0 ] && echo "$out" | grep -q "cannot read the state of pane $pane"'
ok "unreadable pane: nothing is typed"      '! grep -qE "^pane (run|send-keys)" "$STUB_LOG"'
ok "list shows an unreadable pane as unknown" 'grep -qE "^demo +$pane +unknown " <<<"$(serve list)"'
rm "$STUB_PANES.unreadable"
touch "$STUB_PANES.dies"; echo busy > "$STUB_PANES/$pane"; : > "$STUB_LOG"
out=$(CLOZ_SERVE_STOP_TRIES=2 serve demo npm start); rc=$?
ok "unreadable after ctrl+c: says ctrl+c was sent" '[ $rc != 0 ] && grep -q "ctrl+c sent" <<<"$out" && ! grep -q "nothing typed" <<<"$out"'
rm "$STUB_PANES.dies" "$STUB_PANES.unreadable"
touch "$STUB_PANES.down"; : > "$STUB_LOG"
out=$(serve demo npm start); rc=$?
ok "herdr down: fails with a clear message"  '[ $rc != 0 ] && grep -q "cannot tell whether pane $pane" <<<"$out"'
ok "herdr down: opens and types nothing"     '! grep -qE "^(pane (run|send-keys|split)|tab create|workspace create)" "$STUB_LOG"'
out=$(serve stop demo); rc=$?
ok "herdr down: stop fails and keeps the record" '[ $rc != 0 ] && [ -f "$(echo "$CLOZ_HOME"/*/servers/demo)" ]'
ok "herdr down: list shows unknown"          'grep -qE "^demo +$pane +unknown " <<<"$(serve list)"'
rm "$STUB_PANES.down"
. "$S/lib.sh"
ok "no worker records"                      '[ ! -e "$CLOZ_DIR/panes" ] && [ ! -e "$CLOZ_DIR/agents" ] && [ ! -e "$CLOZ_HOME/spawns.jsonl" ]'
serve stop demo >/dev/null; rc=$?
ok "stop closes the pane and drops record"  '[ $rc = 0 ] && [ ! -e "$STUB_PANES/$pane" ] && ! grep -q "^demo " <<<"$(serve list)"'
out=$(serve stop nope); rc=$?
ok "unknown name fails with a clear message" '[ $rc = 1 ] && echo "$out" | grep -q "no server named .nope."'
exit $fail
