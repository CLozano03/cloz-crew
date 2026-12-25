#!/usr/bin/env bash
# cloz-decide on Node: text kept literally, one read and no process per decision, clear error on an old Node. Run: tests/decide-ts.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
unset CLOZ_DIR CLOZ_ORCH_DIR; export CLOZ_HOME=$T/home; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
cd "$T" && git init -q repo && cd repo
evil=$'say "hi" \'x\' $(touch '"$T"$'/pwned) `touch '"$T"$'/pwned` \\n \\\nline2'
id=$("$S/decide.sh" new --from w --title "$evil" --ctx "$evil" --why "$evil" --opt "A: $evil" --opt "B: y" --rec A)
j=$("$S/decide.sh" pending --json | sed 1d)
ok "first title line and whole why shown unchanged" '[ "$(jq -r ".questions[0].question" <<<"$j")" = "${evil%%$'\''\n'\''*}"$'\''\n'\''"Why: $evil" ]'
ok "option shown unchanged" '[ "$(jq -r ".questions[0].options[0].description" <<<"$j")" = "A: $evil" ]'
ok "ctx stored unchanged" '[[ "$("$S/decide.sh" show "$id")" == *$'\''---\n'\''"$evil"$'\''\n\noptions:'\''* ]]'
"$S/decide.sh" answer "$id" "$evil" >/dev/null
ok "answer stored unchanged" '[[ "$("$S/decide.sh" show "$id")" == *"answer: $evil"$'\''\n'\''* ]]'
ok "nothing was executed" '[ ! -e "$T/pwned" ]'
for i in 1 2 3 4 5 6; do "$S/decide.sh" new --from w$i --title t$i --opt "A: x" --opt "B: y" >/dev/null; done
# count, inside the listing Node process, decision-file reads and child processes
cat > "$T/count.cjs" <<'J'
const fs = require("node:fs"), cp = require("node:child_process");
const log = (l) => fs.appendFileSync(process.env.TRACE, l + "\n");
const read = fs.readFileSync;
fs.readFileSync = (p, ...a) => { if (/decisions\/[^/]*\.md$/.test(String(p))) log("read " + p); return read(p, ...a); };
for (const n of ["spawn", "spawnSync", "exec", "execSync", "execFile", "execFileSync"]) { const f = cp[n]; cp[n] = (...a) => { log("proc " + a[0]); return f(...a); }; }
require("node:module").syncBuiltinESMExports();
J
for a in "" --no-sweep; do
  : > "$T/tr"; TRACE=$T/tr NODE_OPTIONS="--require $T/count.cjs" "$S/decide.sh" list $a >/dev/null
  ok "list $a: each decision file read once" '[ "$(grep -c ^read "$T/tr")" = 6 ] && [ -z "$(grep ^read "$T/tr" | sort | uniq -d)" ]'
  ok "list $a: no process per decision" '[ "$(grep -c ^proc "$T/tr")" -le 3 ]'
done
# Node without type stripping: pretend via a preload that hides the feature
echo 'Object.defineProperty(process.features, "typescript", { value: undefined })' > "$T/old.cjs"
out=$(NODE_OPTIONS="--require $T/old.cjs" "$S/decide.sh" list 2>&1); rc=$?
ok "old Node: clear error, exit 1" '[ $rc = 1 ] && [[ $out == *"Node 22.18"* ]]'
exit $fail
