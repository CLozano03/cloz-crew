#!/usr/bin/env bash
# Cross-project spawns report to the spawner: CLOZ_ORCH_DIR routes ALL state to the spawner's dir. Stub herdr. Run: tests/routing.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home HOME=$T/h; mkdir -p "$CLOZ_HOME" "$T/bin" "$HOME/.agents/skills/tdd" "$HOME/.agents/skills/cloz-implement" "$HOME/.agents/skills/ponytail" "$HOME/.agents/skills/cloz-worker-report" "$HOME/.config/cloz"
for n in cloz-implement ponytail; do echo x > "$HOME/.agents/skills/$n/SKILL.md"; done; : > "$HOME/.config/cloz/budget.conf"; echo x > "$HOME/.agents/skills/tdd/SKILL.md"; echo x > "$HOME/.agents/skills/cloz-worker-report/SKILL.md"
export CLOZ_SKILLS_DIR=$HOME/.agents/skills HERDR_ENV=1 STUB_LOG=$T/herdr.log; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cat > "$T/bin/herdr" <<'S'
#!/usr/bin/env bash
echo "$*" >> "$STUB_LOG"
case "$1 $2" in
  "pane run") [[ $4 != *"touch "* ]] || touch "${4##*touch }";;
  "agent get") echo '{"result":{"agent":{"interactive_ready":true,"agent_status":"working"}}}';; # ready at once: else spawn.sh waits 10 s
  "workspace list") echo '{"result":{"workspaces":[]}}';;
  "workspace create") echo '{"result":{"workspace":{"workspace_id":"w1"},"root_pane":{"tab_id":"t1","pane_id":"p1"}}}';;
esac
exit 0
S
chmod +x "$T/bin/herdr"; export PATH="$T/bin:$PATH"
mkticket() { mkdir -p "$1/.scratch/f/issues"; echo s > "$1/.scratch/f/spec.md"; printf 'spec\ntickets\n' > "$1/.scratch/f/.approved"; printf '# 01: a\n\n**Blocked by:** None\n\n- [ ] ok\n' > "$1/.scratch/f/issues/01-x.md"; }
cd "$T"; for r in A B; do git init -q $r; git -C $r -c user.name=t -c user.email=t@t commit -q --allow-empty -m init; done; mkticket B
dirof() { (cd "$1" && env -u CLOZ_ORCH_DIR bash -c '. "$1/lib.sh"; printf %s "$CLOZ_DIR"' _ "$S"); }
DA=$(dirof A); DB=$(dirof B)
# --- cross-project: spawn from B with the orchestrator in A
cd B; out=$(CLOZ_ORCH_DIR=$DA "$S/spawn.sh" --force implement tdd home-1 .scratch/f/issues/01-x.md 2>&1); rc=$?
ok "cross-project spawn succeeds"            '[ $rc = 0 ]'
ok "panes/agents/roots/meta under the spawner's dir" '[ -f "$DA/panes/home-1" ] && [ -f "$DA/agents/home-1" ] && [ "$(cat "$DA/roots/home-1")" = "$T/B" ]'
ok "nothing under the project dir"            '[ ! -e "$DB/panes" ] && [ ! -e "$DB/agents" ] && [ ! -e "$DB/inbox/home-1.md" ]'
ok "worker is told the spawner's inbox path"  'grep -q "write $DA/inbox/home-1.md" "$STUB_LOG"'
ok "worker env exports the spawner's CLOZ_DIR" 'grep -q "CLOZ_DIR=$DA" "$STUB_LOG" || grep -q "CLOZ_DIR=${DA//\//\\\\/}" "$STUB_LOG"'
ok "finish (spawner env) consumes the report there" 'printf "STATUS: DONE\nCHECKS: x\n" > "$DA/inbox/home-1.md"; CLOZ_ORCH_DIR=$DA "$S/finish.sh" home-1 | grep -q "^STATUS: DONE" && [ -f "$DA/done/home-1" ] && [ ! -e "$DB/done" ]'
# --- id collision
cd "$T/B"
mkticket "$T/A"; echo "$T/other" > "$DA/roots/home-1"
o=$(cd "$T/B" && CLOZ_ORCH_DIR=$DA "$S/spawn.sh" --force implement tdd home-1 .scratch/f/issues/01-x.md 2>&1); rc=$?
ok "collision with another project's id: non-zero + message" '[ $rc != 0 ] && echo "$o" | grep -q "id collision"'
echo "$T/B" > "$DA/roots/home-1"; rm -f "$DA/panes/home-1"
o=$(cd "$T/B" && CLOZ_ORCH_DIR=$DA "$S/spawn.sh" --force implement tdd home-1 .scratch/f/issues/01-x.md 2>&1); rc=$?
ok "same project may reuse its id; old done marker cleared" '[ $rc = 0 ] && [ ! -e "$DA/done/home-1" ]'
# --- unchanged without CLOZ_ORCH_DIR
cd "$T/B"; out=$(env -u CLOZ_ORCH_DIR "$S/spawn.sh" --force implement tdd own-1 .scratch/f/issues/01-x.md 2>&1); rc=$?
ok "without CLOZ_ORCH_DIR state goes to the cwd project dir" '[ $rc = 0 ] && [ -f "$DB/panes/own-1" ] && [ ! -e "$DA/panes/own-1" ]'
# --- guard: CLOZ_HOME set + CLOZ_ORCH_DIR outside it -> ORCH_DIR ignored (tests never write into a live orchestrator dir)
X=$T/live-orch; mkdir -p "$X"; d=$(cd "$T/B" && CLOZ_ORCH_DIR=$X bash -c '. "$1/lib.sh"; printf %s "$CLOZ_DIR"' _ "$S")
ok "CLOZ_ORCH_DIR outside CLOZ_HOME is ignored" '[ "$d" = "$DB" ] && [ ! -e "$X/inbox" ]'
exit $fail
