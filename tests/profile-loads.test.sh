#!/usr/bin/env bash
# Profile EXTENSIONS/PACKAGES keys -> clozpi flags, seen in the `herdr agent start` line (stub herdr). Run: tests/profile-loads.test.sh
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home HOME=$T/h CLOZ_PROFILES_DIR=$T/profiles; mkdir -p "$CLOZ_HOME" "$T/bin" "$CLOZ_PROFILES_DIR" "$HOME/.config/cloz"
export HERDR_ENV=1 STUB_LOG=$T/herdr.log CLOZ_ALL_SKILLS=1 PI_CODING_AGENT_DIR=$T/none; : > "$HOME/.config/cloz/budget.conf"; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cat > "$T/bin/herdr" <<'S'
#!/usr/bin/env bash
echo "$*" >> "$STUB_LOG"
case "$1 $2" in
  "pane run") [[ $4 != *"touch "* ]] || touch "${4##*touch }";;
  "workspace list") echo '{"result":{"workspaces":[]}}';;
  "workspace create") echo '{"result":{"workspace":{"workspace_id":"w1"},"root_pane":{"tab_id":"t1","pane_id":"p1"}}}';;
  "agent get") echo '{"result":{"agent":{"interactive_ready":true,"agent_status":"working"}}}';; # ready at once: else spawn.sh waits 10 s
esac
exit 0
S
chmod +x "$T/bin/herdr"; export PATH="$T/bin:$PATH"
cd "$T" && git init -q repo && cd repo && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
mkdir -p .scratch/f/issues; echo s > .scratch/f/spec.md; printf 'spec\ntickets\n' > .scratch/f/.approved; printf '# 01: a\n\n**Blocked by:** None\n\n- [ ] ok\n' > .scratch/f/issues/01-x.md
start() { : > "$STUB_LOG"; "$S/spawn.sh" --force "$1" x "$2" .scratch/f/issues/01-x.md >/dev/null 2>&1; grep '^agent start' "$STUB_LOG"; }
mk() { printf 'KIND=pi\nMODEL=m\nTOOLS=read,bash\nMCP=0\n%s\n' "$2" > "$CLOZ_PROFILES_DIR/$1.conf"; }
mk p0 'EXTENSIONS=0'; mk pl 'EXTENSIONS="foo.ts /abs/bar.ts"'; mk pa 'EXTENSIONS=1'; mk pk 'PACKAGES="npm:pkg-a git:x/y"
EXTENSIONS=0'
a=$(start p0 t0); ok "EXTENSIONS=0 -> -ne"                'grep -q " -ne" <<<"$a"'
ok "mailbox always loaded (EXTENSIONS=0)"                'grep -q -- "-e [^ ]*/pi/extensions/worker-mailbox.ts" <<<"$a"'
a=$(start pl t1); ok "list -> -ne plus only that list"   'grep -q " -ne" <<<"$a" && grep -q -- "-e [^ ]*/pi/extensions/foo.ts" <<<"$a" && grep -q -- "-e /abs/bar.ts" <<<"$a"'
ok "list: mailbox still loaded"                          'grep -q "pi/extensions/worker-mailbox.ts" <<<"$a"'
a=$(start pa t2); ok "EXTENSIONS=1 -> no -ne"            '! grep -q " -ne" <<<"$a"'
ok "EXTENSIONS=1: mailbox loaded"                        'grep -q "worker-mailbox.ts" <<<"$a"'
a=$(start pk t3); ok "PACKAGES -> -e <source> each"      'grep -q -- "-e npm:pkg-a" <<<"$a" && grep -q -- "-e git:x/y" <<<"$a"'
rm -f "$CLOZ_PROFILES_DIR"/*; a=$(start implement t4)
ok "implement: context7 only, no extra extensions" '[[ $a == *"-ne -e "*"/pi/extensions/worker-mailbox.ts -e "*"/pi/extensions/truncate-bash.ts -e builtin:mcp -e builtin:tool-search"* && $a == *mcp__context7__* && $a != *--no-mcp* ]]'
exit $fail
