#!/usr/bin/env bash
# cloz-spawn: values reaching the pane's shell stay one word, a launch that fails or is signalled leaves nothing behind,
# a blocked launch is queued once. Stub `herdr`: `pane run` really runs the line in bash. Run: tests/spawn-launch.test.sh
set -uo pipefail
. "$(dirname "$0")/env.sh"
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
weird="$T/a b's \$HOME \"q\""
export HOME=$T/h CLOZ_HOME="$weird/home"; mkdir -p "$CLOZ_HOME" "$T/bin" "$T/pane" "$HOME/.config/cloz" "$HOME/.claude/projects" "$HOME/.pi/agent/sessions"; : > "$HOME/.config/cloz/budget.conf"
export HERDR_ENV=1 STUB=$T CLOZ_ALL_SKILLS=1 fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cat > "$T/bin/herdr" <<'S'
#!/usr/bin/env bash
echo "$*" >> "$STUB/log"
[ "$1 $2" != "${STUB_FAIL:-}" ] || exit 7
[ "$1 $2" != "${STUB_SLOW:-}" ] || { : > "$STUB/slow"; sleep 2; }
case "$1 $2" in
  "workspace list") echo '{"result":{"workspaces":[]}}';;
  "workspace create") echo '{"result":{"workspace":{"workspace_id":"w1"},"root_pane":{"tab_id":"t1","pane_id":"p1"}}}';;
  "agent get") echo '{"result":{"agent":{"interactive_ready":true,"agent_status":"working"}}}';;
  "pane run") PATH="$STUB/pane:$PATH" bash -c "$4
    case \$PWD in */wt/*) printf %s \"\$PWD\" > \"\$STUB/cwd\";; esac
    [ -z \"\${CLOZ_WORKER:-}\" ] || printf '%s\n' \"\$CLOZ_DIR\" \"\$CLOZPI_HOME\" \"\$CLOZ_WORKER_ID\" > \"\$STUB/env\"" >/dev/null 2>&1 ;;
esac
exit 0
S
printf '#!/bin/sh\nexit 0\n' > "$T/pane/clozpi"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" >> "$STUB/systemd"\n' > "$T/pane/systemd-run"
chmod +x "$T/bin/herdr" "$T"/pane/*; export PATH="$T/bin:$PATH"
git init -q "$weird/repo" && cd "$weird/repo" && git config user.name t && git config user.email t@t && git commit -q --allow-empty -m init
mkdir -p .scratch/f/issues; echo s > .scratch/f/spec.md; printf 'spec\ntickets\n' > .scratch/f/.approved
printf '# 01: a\n\n**Blocked by:** None\n\n- [ ] ok\n' > .scratch/f/issues/01-a.md
. "$S/lib.sh"
spawn() { "$S/spawn.sh" --force implement tdd "$1" .scratch/f/issues/01-a.md; }

CLOZPI_HOME="$weird/pi" CLOZ_WORKER_MEM='1G $(touch pwned) "x"' out=$(CLOZPI_HOME="$weird/pi" CLOZ_WORKER_MEM='1G $(touch pwned) "x"' spawn q1 2>&1); rc=$?
ok "spawns from paths with spaces, quotes and dollars" '[ $rc = 0 ] && [ "$(tail -1 <<<"$out")" = "q1 p1" ]'
ok "worker env arrives whole"  '[ "$(cat "$T/env")" = "$(printf "%s\n" "$CLOZ_DIR" "$weird/pi" implement-q1)" ]'
ok "cd reaches the worktree"   '[ "$(cat "$T/cwd")" = "$CLOZ_DIR/wt/q1" ]'
ok "cgroup file written there" '[ -e "$CLOZ_DIR/cgroup/q1" ]'
ok "memory cap is one word, nothing expanded" 'grep -qxF "MemoryMax=1G \$(touch pwned) \"x\"" "$T/systemd" && [ -z "$(find "$T" -name pwned)" ]'

old() { printf 'STATUS: DONE\nCHECKS: old run\n' > "$CLOZ_DIR/inbox/$1.md"; mkdir -p "$CLOZ_DIR/done"; echo 1 > "$CLOZ_DIR/done/$1"; : > "$T/log"; rm -f "$T/slow"; }
clean() { grep -q '^pane close p1' "$T/log" && [ ! -e "$CLOZ_DIR/panes/$1" ] && [ ! -e "$CLOZ_DIR/agents/$1" ] && [ ! -e "$CLOZ_DIR/orchs/$1" ] &&
  [ -z "$(ls "$CLOZ_DIR/ready" 2>/dev/null)" ] && grep -q 'old run' "$CLOZ_DIR/inbox/$1.md" && [ "$(cat "$CLOZ_DIR/done/$1")" = 1 ] && ! grep -qr 'old run' "$CLOZ_DIR/archive"; }
for step in "pane run" "agent rename" "agent prompt"; do
  old f1; STUB_FAIL=$step spawn f1 >/dev/null 2>&1; rc=$?
  ok "'$step' fails: its exit code, no pane or record, report back" '[ $rc = 7 ] && clean f1'
done
old f1; out=$(STUB_FAIL="agent wait" spawn f1 2>&1); rc=$?
ok "never idle: exit 1, says so, cleaned" '[ $rc = 1 ] && grep -q "^worker f1 (agent implement-f1) did not become idle in 60s. start output: " <<<"$out" && clean f1'
for sig in TERM HUP; do
  for step in "pane run" "agent wait"; do
    old s1; STUB_SLOW=$step "$S/spawn.sh" --force implement tdd s1 .scratch/f/issues/01-a.md >/dev/null 2>&1 & pid=$!
    for _ in $(seq 100); do [ -e "$T/slow" ] && break; sleep 0.1; done
    kill -$sig $pid; wait $pid; rc=$?
    ok "SIG$sig during '$step': killed by it, cleaned" '[ $rc = $((128 + $(kill -l $sig))) ] && clean s1'
  done
done

printf "%s\n" WINDOW_HOURS=5 LIMIT=0 BLOCK_AT=0.9 W_haiku=1 W_sonnet=3 W_opus=15 K_in=1 K_cache_write=1.25 K_cache_read=0.1 K_out=5 MAX_SPAWN_HOUR=0 > "$HOME/.config/cloz/budget.conf"
a=$("$S/spawn.sh" implement tdd b1 .scratch/f/issues/01-a.md 2>/dev/null); ra=$?
b=$("$S/spawn.sh" implement tdd b1 .scratch/f/issues/01-a.md 2>/dev/null); rb=$?
ok "blocked: exit 4 and queued once"  '[ $ra = 4 ] && [ $rb = 4 ] && [ "$(ls "$CLOZ_HOME"/queue/*-b1.json | wc -l)" = 1 ] && grep -q "^already queued: b1" <<<"$b"'
ok "same notice both times" '[ "$(grep -A1 "^NOTIFY" <<<"$a")" = "$(grep -A1 "^NOTIFY" <<<"$b")" ] && grep -q "^NOTIFY HUMAN: Worker b1 is QUEUED: QUOTA BLOCK: hourly spawn quota" <<<"$a" &&
  jq -e ".questions[0].options|map(.label)==[\"wait\",\"raise\",\"direct\"]" <<<"$(grep "^{\"questions" <<<"$a")" >/dev/null'
o=$(CLOZ_NO_QUEUE=1 "$S/spawn.sh" implement tdd b2 .scratch/f/issues/01-a.md 2>&1); rc=$?
ok "CLOZ_NO_QUEUE: gate's code and reason" '[ $rc = 5 ] && grep -q "^QUOTA BLOCK: hourly" <<<"$o"'
exit $fail
