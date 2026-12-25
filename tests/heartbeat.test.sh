#!/usr/bin/env bash
# heartbeat.sh: silent worker -> ping, ping, one decision; signal resets; reported/waiting workers untouched. Fake herdr, isolated CLOZ_HOME.
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
R=$(cd "$(dirname "$0")" && pwd); S=$R/../scripts; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }; fail=0
export CLOZ_HOME=$T/home CLOZ_SILENT_MIN=20; unset HERDR_ENV CLOZ_ORCH_DIR
mkdir -p "$T/bin"; printf '#!/bin/sh\necho "$@" >> %s/herdr.log\n' "$T" > "$T/bin/herdr"; chmod +x "$T/bin/herdr"; PATH=$T/bin:$PATH
cd "$T" && git init -q r && cd r; . "$S/lib.sh"; mkdir -p "$CLOZ_DIR/panes" "$CLOZ_DIR/log" "$CLOZ_DIR/inbox"
for w in quiet done1; do echo %1 > "$CLOZ_DIR/panes/$w"; touch -d '1 hour ago' "$CLOZ_DIR/panes/$w"; done
echo STATUS: DONE > "$CLOZ_DIR/inbox/done1.md"
age() { read -r n _ < "$1"; echo "$n $(( $(date +%s) - 1800 ))" > "$1"; }  # last ping 30 min ago
hb() { "$S/heartbeat.sh" "$@"; }; pings() { grep -c "agent prompt" "$T/herdr.log" 2>/dev/null || echo 0; }
hb >/dev/null; ok "silent worker gets ping 1, reported one is skipped" '[ "$(pings)" = 1 ] && grep -q quiet "$T/herdr.log"'
hb >/dev/null; ok "same window: no second ping" '[ "$(pings)" = 1 ]'
age "$CLOZ_DIR/heartbeat/quiet"; hb >/dev/null; ok "next window: ping 2" '[ "$(pings)" = 2 ]'
age "$CLOZ_DIR/heartbeat/quiet"; out=$(hb)
ok "after max pings: one decision, no more pings" 'echo "$out" | grep -q "decision filed" && [ "$(pings)" = 2 ] && [ "$("$S/decide.sh" list --no-sweep --project all | grep -c "quiet silent")" = 1 ]'
age "$CLOZ_DIR/heartbeat/quiet"; hb >/dev/null; ok "no duplicate decision" '[ "$("$S/decide.sh" list --no-sweep --project all | grep -c "quiet silent")" = 1 ]'
echo "00:00 SIGO x" >> "$CLOZ_DIR/log/quiet.log"; hb >/dev/null; ok "new signal resets state, no ping" '[ ! -f "$CLOZ_DIR/heartbeat/quiet" ] && [ "$(pings)" = 2 ]'
# timer actions: fake systemctl (state = one file per enabled unit), temp config dir
export XDG_CONFIG_HOME=$T/config FAKE=$T/sd; mkdir -p "$FAKE"; U=$XDG_CONFIG_HOME/systemd/user
cat > "$T/bin/systemctl" <<'F'
#!/bin/sh
[ -z "${NOSYSTEMD:-}" ] || exit 1
shift; cmd=$1; shift; for u; do :; done
case $cmd in
  enable) touch "$FAKE/$u";; disable) rm -f "$FAKE/$u";;
  is-enabled|is-active) [ -e "$FAKE/$u" ];;
esac
F
chmod +x "$T/bin/systemctl"
git -c user.name=t -c user.email=t@t commit -q --allow-empty -m i; git worktree add -q "$T/wk" -b wk
unit="cloz-heartbeat@$(systemd-escape -p "$PWD").timer"; echo x > "$FAKE/cloz-heartbeat@other.timer"
ok "status: off at first" '[ "$(hb status)" = "heartbeat timer: off (turn on: cloz-heartbeat on)" ]'
ok "off when never installed is harmless" 'hb off >/dev/null'
ok "on installs units and enables this project" 'hb on >/dev/null && [ -f "$U/cloz-heartbeat@.service" ] && [ -f "$U/cloz-heartbeat@.timer" ] && [ -e "$FAKE/$unit" ]'
ok "on twice is harmless, status: on" 'hb on >/dev/null && hb status | grep -q "^heartbeat timer: on"'
brief() { HERDR_ENV= "$S/start.sh" 2>&1; }
ok "cloz-start: silent about the timer when on" '! brief | grep -q "heartbeat timer"'
ok "off disables only this project" 'hb off >/dev/null && [ ! -e "$FAKE/$unit" ] && [ -e "$FAKE/cloz-heartbeat@other.timer" ]'
ok "cloz-start: one line when off" '[ "$(brief | grep -c "heartbeat timer: off (turn on: cloz-heartbeat on)")" = 1 ]'
ok "on from a worktree acts on the main checkout" '(cd "$T/wk" && hb on >/dev/null) && [ -e "$FAKE/$unit" ] && [ "$(ls "$FAKE" | wc -l)" = 2 ]'
for a in on off status; do ok "no user systemd: $a fails clearly" '! out=$(NOSYSTEMD=1 hb '$a' 2>&1) && echo "$out" | grep -q "no user systemd"'; done
ok "no user systemd: cloz-start works" 'out=$(NOSYSTEMD=1 brief) && echo "$out" | grep -q "Projects with pending work"'
ok "unknown action is rejected, not a pass" '! hb onn 2>/dev/null'
exit $fail
