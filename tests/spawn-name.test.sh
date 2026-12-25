#!/usr/bin/env bash
# cloz-spawn with a ticket-basename task-id: herdr must get a VALID agent name, the rest of the flow keeps the full id.
# Uses a stub `herdr` that validates names like the real one ([a-z][a-z0-9_-]{0,31}). Run: tests/spawn-name.test.sh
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
  "workspace list") echo '{"result":{"workspaces":[]}}';;
  "workspace create") echo '{"result":{"workspace":{"workspace_id":"w1"},"root_pane":{"tab_id":"t1","pane_id":"p1"}}}';;
  "agent get") [ -f "$STUB_LOG.exists" ] || [ -f "$STUB_LOG.names" ] || exit 1
    echo '{"result":{"agent":{"interactive_ready":true,"agent_status":"working"}}}';; # ready at once: else spawn.sh waits 10 s
  "agent start"|"agent wait"|"agent prompt")
    n=$3; [[ $n =~ ^[a-z][a-z0-9_-]{0,31}$ ]] || { echo "invalid agent name: $n" >&2; exit 1; }
    [ "$2" = start ] && echo "$n" >> "${STUB_LOG}.names";;
esac
exit 0
S
chmod +x "$T/bin/herdr"; export PATH="$T/bin:$PATH"
cd "$T" && git init -q repo && cd repo && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
id=01-adapter-multi-app-con-un-nombre-largo
mkdir -p .scratch/f/issues; echo s > .scratch/f/spec.md ; printf 'spec\ntickets\n' > .scratch/f/.approved; printf '# 01: a\n\n**Blocked by:** None\n\n- [ ] ok\n' > .scratch/f/issues/$id.md
out=$("$S/spawn.sh" --force implement tdd "$id" ".scratch/f/issues/$id.md" 2>&1); rc=$?
ok "spawn accepts the full ticket basename (rc 0)"   '[ $rc = 0 ]'
ok "prints the full task-id, not the agent name"     'echo "$out" | grep -q "^$id p1$"'
name=$(cat "$T/herdr.log.names" 2>/dev/null)
ok "herdr got a valid name that starts with the profile" '[[ $name =~ ^[a-z][a-z0-9_-]{0,31}$ ]] && [[ $name == implement-* ]]'
ok "start, wait and prompt all used that same name"  '[ "$(grep -E "^agent (start|wait|prompt) " "$STUB_LOG" | awk "{print \$3}" | sort -u)" = "$name" ]'
ok "first worker's tab is named worker-<profile>"    'grep -q "^tab rename t1 worker-implement" "$STUB_LOG"'
. "$S/lib.sh"
ok "state keeps the task-id (panes/<id>)"            '[ -f "$CLOZ_DIR/panes/$id" ]'
ok "agents/<id> records the herdr name"              '[ "$(cat "$CLOZ_DIR/agents/$id")" = "$name" ]'
ok "worker is told the full inbox path"              'grep -q "inbox/$id.md" "$STUB_LOG"'
ok "quota ledger records the agent name"             'tail -1 "$CLOZ_HOME/spawns.jsonl" | jq -e --arg n "$name" ".id==\$n" >/dev/null'
ok "send accepts the task-id (mailbox keyed by name)" '"$S/send.sh" "$id" hi >/dev/null 2>&1; grep -q "^agent prompt $name " "$STUB_LOG"'
ok "close_worker_pane removes panes/ and agents/"    'close_worker_pane "$id"; [ ! -f "$CLOZ_DIR/panes/$id" ] && [ ! -f "$CLOZ_DIR/agents/$id" ]'
rm -f "$T/herdr.log.names"
out=$("$S/spawn.sh" --force implement tdd t01 ".scratch/f/issues/$id.md" 2>&1); rc=$?
ok "short id gets <profile>-<id>"                    '[ $rc = 0 ] && [ "$(cat "$T/herdr.log.names")" = implement-t01 ]'
ok "agent_name finds the recorded name from the task-id" '[ "$(CLOZ_DIR=$CLOZ_DIR agent_name t01)" = implement-t01 ]'
ok "no record: legacy derivation (old ids keep working)" '[ "$(CLOZ_DIR=/nonexistent agent_name 01-x)" = t01-x ]'
touch "$T/herdr.log.exists"; : > "$STUB_LOG"
out=$("$S/spawn.sh" --force implement tdd t01 ".scratch/f/issues/$id.md" 2>&1); rc=$?
ok "respawn of an existing agent name renames the old one first" '[ $rc = 0 ] && grep -q "^agent rename implement-t01 old" "$STUB_LOG"'
# A name still alive in another feature of the repo is refused before anything is created or touched (graph-engine/05).
rm -f "$T/herdr.log.exists"; mkdir -p .scratch/g/issues; cp .scratch/f/issues/$id.md .scratch/g/issues/; cp .scratch/f/spec.md .scratch/f/.approved .scratch/g/
snap() { { find "$CLOZ_HOME" -type f -exec cksum {} + ; git for-each-ref; git worktree list; } | sort; }
g() { "$S/spawn.sh" --force implement tdd "$1" ".scratch/g/issues/$id.md" 2>&1; }
refused() { : > "$STUB_LOG"; before=$(snap); out=$(g "$1"); rc=$?; [ $rc != 0 ] && grep -q "still alive in feature f.*another name" <<<"$out" && [ "$before" = "$(snap)" ] && ! grep -qv "^\(pane\|agent\) get" "$STUB_LOG"; }
ok "unmerged in feature f: refused in g, nothing touched" 'refused t01'
out=$("$S/spawn.sh" --force implement tdd t01 ".scratch/f/issues/$id.md" 2>&1); rc=$?
ok "the same ticket of the same feature relaunches"   '[ $rc = 0 ]'
mkdir -p "$CLOZ_HOME/queue"; printf '{"id":"q01","root":"%s","ticket":"%s"}\n' "$PWD" "$PWD/.scratch/f/issues/$id.md" > "$CLOZ_HOME/queue/1-q01.json"
ok "queued in feature f: refused in g"                'refused q01'
echo w > "$CLOZ_DIR/wt/t01/w.txt"; "$S/wt.sh" merge t01 >/dev/null 2>&1; rm -f "$CLOZ_DIR/panes/t01"
out=$(g t01); rc=$?
ok "merged (worktree left behind): g starts in its own worktree" '[ $rc = 0 ] && [ "$(git -C "$CLOZ_DIR/wt/t01" rev-parse --abbrev-ref HEAD)" = cloz/g/t01 ]'
exit $fail
