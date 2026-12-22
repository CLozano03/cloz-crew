#!/usr/bin/env bash
# cloz-spawn waits for the pane's ready signal: ready, late, never-ready, stale signals. Stub `herdr`: `pane run` plays
# the pane shell (STUB_MODE = seconds until it signals, or "never"); `pane close` kills it. Run: tests/spawn-ready.test.sh
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home HOME=$T/h; mkdir -p "$CLOZ_HOME" "$T/bin" "$HOME/.config/cloz"; : > "$HOME/.config/cloz/budget.conf"
for n in tdd cloz-implement ponytail cloz-worker-report; do mkdir -p "$HOME/.agents/skills/$n"; echo x > "$HOME/.agents/skills/$n/SKILL.md"; done
export CLOZ_SKILLS_DIR=$HOME/.agents/skills HERDR_ENV=1 STUB_LOG=$T/herdr.log; unset CLOZ_ORCH_DIR CLOZ_WORKSPACE CLOZ_READY_TIMEOUT; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cat > "$T/bin/herdr" <<'S'
#!/usr/bin/env bash
echo "$*" >> "$STUB_LOG"
case "$1 $2" in
  "workspace list") echo '{"result":{"workspaces":[]}}';;
  "workspace create") echo '{"result":{"workspace":{"workspace_id":"w1"},"root_pane":{"tab_id":"t1","pane_id":"p1"}}}';;
  "agent get") exit 1;;
  "pane run") [[ $4 == *"touch "* ]] || exit 0; f=${4##*touch }
    case $STUB_MODE in never) ;; exec) PATH="$STUB_BIN:$PATH" bash -c "$4" >/dev/null 2>&1;; 0) touch "$f";; *) (sleep "$STUB_MODE"; touch "$f") >/dev/null 2>&1 & echo $! > "$STUB_LOG.shell";; esac;;
  "pane close") [ ! -f "$STUB_LOG.shell" ] || kill "$(cat "$STUB_LOG.shell")" 2>/dev/null;;
esac
exit 0
S
chmod +x "$T/bin/herdr"; export PATH="$T/bin:$PATH" STUB_BIN=$T/pane-bin
mkdir -p "$STUB_BIN"; printf '#!/bin/sh\nexit "${STUB_CLOZPI_RC:-0}"\n' > "$STUB_BIN/clozpi"; chmod +x "$STUB_BIN/clozpi"
cd "$T" && git init -q repo && cd repo && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
mkdir -p .scratch/f/issues; echo s > .scratch/f/spec.md; printf 'spec\ntickets\n' > .scratch/f/.approved
printf '# 01: a\n\n**Blocked by:** None\n\n- [ ] ok\n' > .scratch/f/issues/01-a.md
. "$S/lib.sh"
spawn() { : > "$STUB_LOG"; rm -f "$STUB_LOG.shell"; out=$(STUB_MODE=$1 "$S/spawn.sh" --force implement tdd "$2" .scratch/f/issues/01-a.md 2>&1); rc=$?; }
signals() { find "$CLOZ_DIR" -path '*ready*' -type f; }
clean() { grep -q '^pane close p1' "$STUB_LOG" && ! grep -q '^agent start' "$STUB_LOG" && [ ! -e "$CLOZ_DIR/panes/$1" ] && [ ! -e "$CLOZ_DIR/agents/$1" ] && [ ! -e "$CLOZ_DIR/orchs/$1" ] && [ -z "$(signals)" ]; }

spawn 0 r1
ok "ready pane: spawns, signal removed"       '[ $rc = 0 ] && grep -q "^agent start" "$STUB_LOG" && [ -z "$(signals)" ]'
ok "spawn records the ticket (tickets/<id>)"     'grep -q "/.scratch/f/issues/01-a.md$" "$CLOZ_DIR/tickets/r1"'
ok "signal is asked for outside panes/"       'grep -q "touch $CLOZ_DIR/ready/" "$STUB_LOG"'
spawn 7 r2
ok "slow shell (7 s) still spawns"            '[ $rc = 0 ] && grep -q "^agent start" "$STUB_LOG" && [ -z "$(signals)" ]'
CLOZ_READY_TIMEOUT=1 spawn 3 r3
ok "too late: fails with a clear error"       '[ $rc != 0 ] && echo "$out" | grep -q "pane p1 not ready after 1s"'
sleep 3
ok "too late: no pane, record or signal left" 'clean r3'
mkdir -p "$CLOZ_DIR/ready" "$CLOZ_DIR/panes"; touch "$CLOZ_DIR/ready/r4" "$CLOZ_DIR/panes/r4.ready"
CLOZ_READY_TIMEOUT=1 spawn never r4; rm -f "$CLOZ_DIR/ready/r4" "$CLOZ_DIR/panes/r4.ready"
ok "never ready, stale signals ignored"       '[ $rc != 0 ] && echo "$out" | grep -q "not ready"'
ok "never ready: no pane, record or signal"   'clean r4'
spawn exec r5
ok "clozpi --print-env ok: pane signals, spawns" '[ $rc = 0 ] && grep -q "^agent start" "$STUB_LOG"'
STUB_CLOZPI_RC=1 CLOZ_READY_TIMEOUT=1 spawn exec r6
ok "clozpi --print-env fails: clear error"    '[ $rc != 0 ] && echo "$out" | grep -q "pane p1 not ready after 1s"'
ok "clozpi fails: no pane, record or signal"  'clean r6'
# the limit is CLOZ_DEAD_GRACE - 30: a small grace keeps the test short
CLOZ_DEAD_GRACE=31 CLOZ_READY_TIMEOUT=600 spawn 3 r7; sleep 3
ok "timeout above the start grace is capped"  '[ $rc != 0 ] && echo "$out" | grep -q "not ready after 1s"'
t0=$(date +%s); CLOZ_DEAD_GRACE=33 spawn 2 r9
ok "grace restarts once the pane is ready"    '[ $rc = 0 ] && [ $(( $(stat -c %Y "$CLOZ_DIR/panes/r9") - t0 )) -ge 2 ]'
touch -d '1 hour ago' "$CLOZ_DIR/panes/old.ready"
out=$("$S/finish.sh" --dead old.ready 2>&1)
ok "leftover panes/*.ready: no dead notice, file removed" '[ -z "$out" ] && [ ! -e "$CLOZ_DIR/panes/old.ready" ]'
exit $fail
