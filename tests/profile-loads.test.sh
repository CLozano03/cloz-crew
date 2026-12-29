#!/usr/bin/env bash
# Profile EXTENSIONS/PACKAGES keys -> clozpi flags, seen in the `herdr agent start` line (stub herdr). Run: tests/profile-loads.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
RT=${CLOZPI_RUNTIME:-$HOME/.cloz-pi/runtime/node_modules}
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
ok "implement: context7 only, no extra extensions" '[[ $a == *"-ne -e "*"/pi/extensions/worker-mailbox.ts -e "*"/pi/extensions/truncate-bash.ts -e "*"/pi/extensions/guard.ts -e builtin:mcp -e builtin:tool-search"* && $a == *mcp__context7__* && $a != *--no-mcp* ]]'

echo "find x" > brief.md; printf '# 02: b\n\n- [ ] ok\n' > .scratch/f/issues/02-bad.md
go() { : > "$STUB_LOG"; "$S/spawn.sh" --force research research "$1" "$2" >/dev/null 2>&1; grep '^agent start' "$STUB_LOG"; }
a=$(go t5 brief.md); ok "research: a free brief launches, with web tools and no shell" '[[ $a == *web_search* && $a == *"-e npm:pi-web-access@"* && $a != *bash,* && $a != *,bash* ]]'
a=$(go t6 .scratch/f/issues/02-bad.md); ok "research: a malformed ticket is still refused" '[ -z "$a" ]'

# the guard: loaded once whatever EXTENSIONS says, and refusing in the worker the launch really builds.
# The launch arguments go through pi's own loader, with the repo's pi/ installed as a package (as install.sh does).
if [ ! -d "$RT/@earendil-works/pi-coding-agent" ]; then echo "skip guard checks: no cloz-pi runtime at $RT"; exit $fail; fi
mkdir -p "$T/agent"; printf '{"packages":["%s"]}' "${S%/scripts}/pi" > "$T/agent/settings.json"
cat > "$T/call.mjs" <<'JS'
// call.mjs <launch line> <tool> <command|path>: how many guards pi loads, or the guard's answer in a pane with a TUI and nobody at it.
const [line, tool, arg] = process.argv.slice(2);
const { DefaultResourceLoader, SettingsManager } = await import(`${process.env.RT}/@earendil-works/pi-coding-agent/dist/index.js`);
const words = line.split(" "), cwd = process.cwd(), agentDir = process.env.AGENT;
const loader = new DefaultResourceLoader({ cwd, agentDir, settingsManager: SettingsManager.create(cwd, agentDir), noExtensions: words.includes("-ne"),
  additionalExtensionPaths: words.filter((w, i) => words[i - 1] === "-e" && !w.startsWith("builtin:")) });
await loader.reload();
const guards = loader.getExtensions().extensions.filter((e) => e.path.endsWith("/guard.ts"));
if (!tool) console.log(guards.length);
else {
  const never = () => new Promise(() => setInterval(() => {}, 1000)); // a dialog nobody answers
  const r = await guards[0].handlers.get("tool_call")[0]({ toolName: tool, input: tool === "bash" ? { command: arg } : { path: arg } }, { cwd, hasUI: true, mode: "tui", ui: { confirm: never, custom: never } });
  console.log(r?.block ? r.reason : "pass");
}
process.exit(0);
JS
load() { RT=$RT AGENT=$T/agent timeout 20 node "$T/call.mjs" "$@" 2>/dev/null; }
mk g0 'EXTENSIONS=0'; mk gl 'EXTENSIONS="guard.ts foo.ts"'; mk g1 'EXTENSIONS=1'
for n in g0 gl g1; do a=$(start $n $n); ok "$n: guard loaded exactly once" '[ "$(load "$a")" = 1 ]'; done
rm -f "$CLOZ_PROFILES_DIR"/*
launch() { a=$(start "$1" "$2"); env_line=$(grep -o 'export CLOZ_WORKER=1[^;]*' "$STUB_LOG"); }
call() { (eval "$env_line"; load "$a" "$1" "$2"); }
refused() { local r; r=$(call "$1" "$2") && [ "$r" != pass ] && [[ $r == *"$3"* ]]; }
passes() { [ "$(call "$1" "$2")" = pass ]; }
launch implement g2
ok "worker: stash refused"                   'refused bash "git stash" "git stash"'
ok "worker: non-temporary delete refused"    'refused bash "rm -rf /srv/projects" "rm -rf"'
ok "worker: sensitive write refused"         'refused write .env sensitive'
ok "worker: long sleep advice works without bg_run" 'refused bash "sleep 60" "sleep 20"'
ok "worker: temporary delete passes"         'passes bash "rm -rf /tmp/x/y"'
ok "worker: commit passes"                   'passes bash "git add -A && git commit -m x"'
ok "worker: report write passes"             'passes write "$CLOZ_HOME/inbox/g2.md"'
ok "worker: code edit passes"                'passes edit src/a.ts'
launch review g3
ok "review: denied push refused"             'refused bash "git push" "may not push"'
ok "review: read-only code edit refused"     'refused write src/a.ts Read-only'
ok "review: report write passes"             'passes write "$CLOZ_HOME/inbox/g3.md"'
launch tidy g4
ok "tidy: approved cleanup passes"           'passes bash "git commit -m x && git push && git branch -d old && git worktree remove ../old"'
ok "tidy: plan write passes"                 'passes write "$CLOZ_HOME/tidy-plan.md"'
exit $fail
