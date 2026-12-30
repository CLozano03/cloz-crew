#!/usr/bin/env bash
# doctor.sh [--full] -> end-to-end health check of the planning flow (cloz-plan) without calling any model: deps, commands, skills,
# upstream drift, gates run against good/bad fixtures, guard tests. --full also runs tests/run.sh --all. Exit 1 on any FAIL; WARN does not fail.
set -uo pipefail
here=$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd); fails=0; warns=0
ok() { echo "ok    $*"; }; warn() { echo "WARN  $*"; warns=$((warns+1)); }; fail() { echo "FAIL  $*"; fails=$((fails+1)); }
expect() { local want=$1 name=$2; shift 2; "$@" >/dev/null 2>&1; local got=$?; [ "$got" = "$want" ] && ok "$name (exit $want)" || fail "$name: exit $got, expected $want"; }

echo "# deps and commands"
for c in git jq node; do command -v "$c" >/dev/null && ok "$c" || fail "$c missing"; done
# cloz-finish cannot process a worker report without it
if node "$here/scripts/lib/run-ts.mjs" graph/flow.mts >/dev/null 2>&1; then ok LangGraph
  node "$here/scripts/lib/graph/bundle.mjs" --check || warn "LangGraph bundle missing or old, cloz-finish is slower: run bootstrap.sh, or: node $here/scripts/lib/graph/bundle.mjs"
else fail "LangGraph cannot be loaded: run bootstrap.sh, or: npm ci --ignore-scripts --omit=dev --prefix $here/scripts/lib/graph"; fi
command -v herdr >/dev/null && ok herdr || warn "herdr missing (workers cannot launch)"
[ "${HERDR_ENV:-}" = 1 ] && ok "inside herdr" || warn "HERDR_ENV not set (fine for planning, not for spawning)"
for s in "$here"/scripts/*.sh; do n=$(basename "$s" .sh); [ "$n" = lib ] && continue
  [ "$(readlink -f "$(command -v "cloz-$n" 2>/dev/null)")" = "$s" ] || fail "cloz-$n not linked to this repo (run install.sh)"; done

echo "# skills"
for d in "$here"/skills/*/; do n=$(basename "$d"); f=$d/SKILL.md
  [ -f "$f" ] || { fail "$n: no SKILL.md"; continue; }
  [ "$(sed -n 's/^name: //p' "$f" | head -1)" = "$n" ] || fail "$n: frontmatter name != dir"
  grep -q '^description: .\{20,\}' "$f" || fail "$n: description missing or too short"
  [ "$(readlink -f ~/.agents/skills/"$n" 2>/dev/null)" = "${d%/}" ] || fail "$n: ~/.agents/skills/$n not linked to this repo (run install.sh)"
  grep -q '^disable-model-invocation' "$f" && warn "$n: disable-model-invocation set"
  for p in $(grep -o '~/\.agents/skills/[a-z0-9-]*/[A-Za-z-]*\.md' "$f" | sort -u); do [ -f "${p/#\~/$HOME}" ] || fail "$n: references missing $p"; done
  for c in $(grep -o '`cloz-[a-z][a-z-]*' "$f" | tr -d '`' | sort -u); do b=${c#cloz-}
    [ -f "$here/scripts/$b.sh" ] || [ -d "$here/skills/$c" ] || fail "$n: mentions $c, which is neither a script nor a skill"; done
done
for s in cloz-spec cloz-tickets; do grep -q "\`$s\`" "$here/skills/cloz-plan/SKILL.md" || fail "cloz-plan does not use $s"; done
ok "skills checked"

echo "# callable skills we use as-is (must exist and stay model-invocable) and profile skills"
for n in grilling domain-modeling tdd code-review research prototype; do f=~/.agents/skills/$n/SKILL.md
  [ -f "$f" ] || { fail "$n missing in ~/.agents/skills"; continue; }
  grep -q '^disable-model-invocation: true' "$f" && fail "$n became human-only: copy it into skills/ as cloz-$n" || ok "$n callable"; done
for c in "$here"/profiles/*.conf; do for n in $(sed -n 's/^SKILLS="\(.*\)"/\1/p' "$c"); do
  [ -f ~/.agents/skills/$n/SKILL.md ] || [ -f ~/.pi/agent/npm/node_modules/@dietrichgebert/ponytail/skills/$n/SKILL.md ] || compgen -G "$HOME/.pi/agent/git/*/*/*/skills/$n/SKILL.md" >/dev/null || fail "$(basename "$c"): skill $n not found"; done; done

echo "# upstream drift (human-only originals we copied; informational)"
while read -r h n; do [ -n "$n" ] || continue; f=~/.agents/skills/$n/SKILL.md
  [ -f "$f" ] || { warn "upstream $n gone"; continue; }
  [ "$(sha256sum "$f" | cut -d' ' -f1)" = "$h" ] && ok "$n unchanged" || warn "upstream $n changed: diff it against cloz-${n#to-}, then refresh skills/UPSTREAM.sha"; done < "$here/skills/UPSTREAM.sha"

echo "# gates against fixtures"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; cd "$t" && git init -q . && export CLOZ_HOME="$t/state"; unset CLOZ_ORCH_DIR CLOZ_ANY_TICKET
mk() { mkdir -p "$1/issues"; printf '# Spec\n' > "$1/spec.md"; printf 'spec\ntickets\n' > "$1/.approved"
  printf '# 01: T\n**What to build:** x\n**Blocked by:** None (can start immediately)\n**Status:** ready-for-agent\n- [ ] works\n' > "$1/issues/01-t.md"; }
F=.scratch; mk $F/good;                                   expect 0 "good ticket passes ticket-check" "$here/scripts/ticket-check.sh" $F/good/issues/01-t.md
mk $F/nb; sed -i '/Blocked by/d' $F/nb/issues/01-t.md;     expect 6 "ticket without Blocked by rejected" "$here/scripts/ticket-check.sh" $F/nb/issues/01-t.md
mk $F/nc; sed -i '/- \[ \]/d' $F/nc/issues/01-t.md;        expect 6 "ticket without criteria rejected" "$here/scripts/ticket-check.sh" $F/nc/issues/01-t.md
mk $F/ns; rm $F/ns/spec.md;                                expect 6 "ticket without spec rejected" "$here/scripts/ticket-check.sh" $F/ns/issues/01-t.md
mk $F/na; rm $F/na/.approved;                              expect 6 "unapproved ticket rejected" "$here/scripts/ticket-check.sh" $F/na/issues/01-t.md
mkdir -p $F/p; expect 6 "approve spec needs spec.md" "$here/scripts/phase.sh" approve spec p
printf '# Spec\n' > $F/p/spec.md; expect 6 "approve tickets before spec refused" "$here/scripts/phase.sh" approve tickets p
expect 0 "approve spec" "$here/scripts/phase.sh" approve spec p
expect 0 "approve tickets after spec" "$here/scripts/phase.sh" approve tickets p
"$here/scripts/status.sh" good >/dev/null 2>&1 && ok "status reads a good feature" || fail "status.sh fails on a good feature"
[ -s "$here/rules/secrets.rule" ] && ok "policy rule present" || fail "rules/secrets.rule missing"
cd "$here"

echo "# guard (pi)"
if [ -d "$HOME/.cloz-pi/runtime/node_modules" ]; then
  expect 0 "guard tests" pi/scripts/test.sh tests/guard-herdr.test.ts tests/guard-git.test.ts
else warn "no pi runtime: guard tests skipped"; fi
sp=~/.pi/agent/settings.json; jq -e '.packages[]? | select(endswith("cloz-crew/pi"))' "$sp" >/dev/null 2>&1 && ok "cloz-pi package enabled" || warn "cloz-pi not in $sp packages"

if [ "${1:-}" = --full ]; then echo "# test suite"
  expect 0 "tests/run.sh --all" bash tests/run.sh --all; fi
echo; echo "doctor: $fails FAIL, $warns WARN"; [ $fails = 0 ]
