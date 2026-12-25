#!/usr/bin/env bash
# cloz-decide: parallel sweeps, shell-version order/title lines, header text that looks like a field or separator.
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
unset CLOZ_DIR CLOZ_ORCH_DIR; export CLOZ_HOME=$T/home LC_ALL=en_US.UTF-8; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
D=$CLOZ_HOME/decisions; mkdir -p "$D/done"; cd "$T" && git init -q repo && cd repo
dec() { # id created default urgency
  printf '%s\n' "id: $1" "from: w" "worker: w" "type: decision" "project: none" "urgency: $4" "status: open" "created: $2" "expires_at: 1" "title: t $1" --- ctx "" "options:" "- A: x" "- B: y" "recommended: none" "default_if_ignored: $3" > "$D/$1.md"; }
# --- parallel sweeps: a third archived, a third answered by default, a third only marked stale
bad=0; lost=0
for round in 1 2 3; do
  rm -f "$D"/*.md "$D"/done/*.md
  for i in $(seq 100); do dec a$i 2020-01-01T00:00:00+00:00 none today; dec d$i "$(date -Is)" B whenever; dec s$i "$(date -Is)" none today; done
  pids=(); for p in $(seq 15); do if ((p % 2)); then "$S/decide.sh" list; else "$S/decide.sh" pending; fi >/dev/null 2>>"$T/err" & pids+=($!); done
  for p in "${pids[@]}"; do wait "$p" || bad=$((bad+1)); done
  [ "$(ls "$D"/done/a*.md "$D"/done/d*.md "$D"/s*.md | wc -l)" = 300 ] && [ "$(ls "$D"/*.md "$D"/done/*.md | wc -l)" = 300 ] || lost=1
  [ "$(cat "$D"/done/d*.md | grep -c '^answer: ')" = 100 ] && [ "$(cat "$D"/s*.md | grep -c '^stale: ')" = 100 ] || lost=1
  [ "$(grep -l '^status: unanswered' "$D"/done/a*.md | wc -l)" = 100 ] && [ "$(cat "$D"/done/a*.md | grep -c '^options:')" = 100 ] || lost=1
done
ok "parallel list/pending all exit 0" '[ $bad = 0 ] || { echo "$bad failed"; head -3 "$T/err"; false; }'
ok "no decision lost, duplicated or changed twice" '[ $lost = 0 ]'
# --- order and title lines as the shell version
rm -f "$D"/*.md "$D"/done/*.md
for n in B-2 a-b; do dec $n "$(date -Is)" none today; sed -i "s/^expires_at: .*/expires_at: none/; s/^title: .*/title: first $n\nsecond $n/" "$D/$n.md"; done
ok "list order follows the locale" '[ "$("$S/decide.sh" list | cut -d" " -f1 | paste -sd,)" = a-b,B-2 ]'
ok "pending text: locale order, first title line only" '[ "$("$S/decide.sh" pending)" = $'\''a-b: first a-b\nB-2: first B-2'\'' ]'
ok "pending json: locale order" '[ "$("$S/decide.sh" pending --json | sed 1d | jq -r "[.questions[].id]|join(\",\")")" = a-b,B-2 ]'
ok "pending json: first title line only" '[ "$("$S/decide.sh" pending --json | sed 1d | jq -r ".questions[0].question")" = "first a-b" ]'
# --- lines of --why / --ctx that look like a field or a separator
rm -f "$D"/*.md
why=$'r\nexample: fake\n---\nstatus: closed\ntitle: fake\nstale: yes\nescalation: act'
ctx=$'c\n---\noptions:\n- Z: fake\nrecommended: Z\nstatus: open\nlast'
id=$("$S/decide.sh" new --from w --title real --why "$why" --ctx "$ctx" --opt "A: x" --opt "B: y" --rec A)
q=$("$S/decide.sh" pending --json | sed 1d)
ok "why shown whole, no fake example/title/stale" '[ "$(jq -r ".questions[0].question" <<<"$q")" = "real"$'\''\n'\''"Why: $why" ]'
ok "options come from --opt only" '[ "$(jq -r "[.questions[0].options[].label]|join(\",\")" <<<"$q")" = "A (Recommended),B" ]'
ok "list: open, not stale" '[ "$("$S/decide.sh" list)" = "$id [today/decision] w: real" ]'
ok "whole context kept in the body" 'grep -qx -- "- Z: fake" "$D/$id.md" && grep -qx last "$D/$id.md"'
ok "dashboard reader sees the real title and status" '[ "$(python3 -c "import ast,sys;n={};exec(compile(ast.Module([f for f in ast.parse(open(sys.argv[1]).read()).body if getattr(f,\"name\",\"\")==\"kv\"],[]),\"web\",\"exec\"),n);d=n[\"kv\"](sys.argv[2]);print(d.get(\"status\"),d.get(\"title\"))" "$S/lib/web.py" "$D/$id.md")" = "open real" ]'
# not expired, has a default, asking worker reported DONE, created long ago: STALE, never archived
rm -f "$D"/*.md "$D"/done/*.md; mkdir -p "$T/cz/inbox"
dec keep 2020-01-01T00:00:00+00:00 B whenever; sed -i "s/^expires_at: .*/expires_at: none/; s/^worker: .*/worker: wk/" "$D/keep.md"
printf 'STATUS: DONE\nCHECKS: x\n' > "$T/cz/inbox/wk.md"; CLOZ_DIR=$T/cz "$S/decide.sh" sweep 2>/dev/null
ok "stale by worker with a default is marked, not archived" '[ -f "$D/keep.md" ] && grep -q "^stale: " "$D/keep.md"'
exit $fail
