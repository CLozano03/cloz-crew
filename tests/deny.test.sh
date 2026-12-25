#!/usr/bin/env bash
# DENY= in profiles: spawn exports CLOZ_DENY; unknown names fail. Run: tests/deny.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home HOME=$T/h; mkdir -p "$CLOZ_HOME" "$T/bin" "$HOME/.config/cloz/profiles"; : > "$HOME/.config/cloz/budget.conf"
for n in implement tdd ponytail cloz-worker-report; do mkdir -p "$HOME/.agents/skills/$n"; echo x > "$HOME/.agents/skills/$n/SKILL.md"; done
export CLOZ_SKILLS_DIR=$HOME/.agents/skills HERDR_ENV=1 STUB_LOG=$T/herdr.log CLOZ_PROFILES_DIR=$HOME/.config/cloz/profiles; fail=0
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
cd "$T" && git init -q repo && cd repo; mkdir -p .scratch/f/issues; echo s > .scratch/f/spec.md ; printf 'spec\ntickets\n' > .scratch/f/.approved; printf '# 01: a\n\n**Blocked by:** None\n\n- [ ] ok\n' > .scratch/f/issues/01-a.md
P=$HOME/.config/cloz/profiles
printf 'KIND=pi\nTOOLS=read,bash\nDENY=push,merge,send\n' > $P/den.conf
printf 'KIND=pi\nTOOLS=read,bash\n' > $P/open.conf
printf 'KIND=pi\nTOOLS=read,bash\nDENY=push,puhs\n' > $P/typo.conf
"$S/spawn.sh" --force den tdd t1 .scratch/f/issues/01-a.md
ok "DENY profile exports CLOZ_DENY"   'grep -q "CLOZ_DENY=push\\\\,merge\\\\,send\|CLOZ_DENY=push,merge,send" "$STUB_LOG"'
: > "$STUB_LOG"; "$S/spawn.sh" --force open tdd t2 .scratch/f/issues/01-a.md >/dev/null 2>&1
ok "profile without DENY exports nothing" '! grep -q "CLOZ_DENY=[a-z]" "$STUB_LOG" && grep -q "CLOZ_WORKER=1" "$STUB_LOG"'
out=$("$S/spawn.sh" --force typo tdd t3 .scratch/f/issues/01-a.md 2>&1); rc=$?
ok "unknown DENY name fails and names it" '[ $rc != 0 ] && echo "$out" | grep -q puhs'
ok "review.conf denies push,merge,send" 'grep -qx "DENY=push,merge,send" "$S/../profiles/review.conf"'
exit $fail
