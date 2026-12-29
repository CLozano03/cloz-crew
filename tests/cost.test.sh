#!/usr/bin/env bash
# Cost of a feature: cloz-status shows it, cloz-finish files ONE decision over CLOZ_FEATURE_USD. Run: tests/cost.test.sh
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/status.setup.sh"
export CLOZ_SPAWN_CMD=true
repo=$T/repo
I=.scratch/f/issues; mkdir -p "$I"; tk 01 None; tk 02 None
# ev <id> <ts> <feature> [project] [ticket]; use <id> <started> <usd|null>
ev() { jq -cn --arg id "$1" --argjson ts "$2" --arg f "$3" --arg p "${4:-$repo}" --arg t "${5:-}" '{project:$p,id:$id,ts:$ts,feature:$f,ticket:$t,type:"worker.started"}' >> "$CLOZ_HOME/events.jsonl"; }
use() { jq -cn --arg id "$1" --argjson s "$2" --argjson c "$3" '{id:$id,started:$s,tokens:{cost_usd:$c}}' >> "$CLOZ_HOME/usage.jsonl"; }
estado() { "$S/status.sh" "$I" 2>/dev/null | head -1; }
json() { "$S/status.sh" "$I" --json 2>/dev/null | jq -c .cost_usd; }

ok "no logs: nothing added, null" '[[ $(estado) != *\$* ]] && [ "$(json)" = null ]'
ev 01-x 1000 f; use 01-x 1001 1
ev 01-x-review 2000 ""; use 01-x-review 2001 0.5          # review: the feature of its base id
ev 03-fix-x 3000 f; use 03-fix-x 3000 0.25                # fix
ev 01-x 4000 f; use 01-x 4010 1.25                        # relaunch
ev t02 5000 "" "$repo" .scratch/f/issues/02-x.md; use t02 5000 0.21  # no feature, relative ticket
ev 01-x 6000 g; use 01-x 6000 100                         # other feature, same id
ev 01-x-review 6500 ""; use 01-x-review 6500 100          # its review
ev 01-x 7000 f /elsewhere; use 01-x 7000 100              # other project
use 01-x 9000 100                                         # no start within 120 s
ok "fixes, reviews, relaunches; only this feature and project" '[[ $(estado) == *" · 3.21 \$" ]]'
ok "--json cost_usd" '[ "$(json | jq ". - 3.21 | fabs < 1e-9")" = true ]'
ok "still at most 3 lines" '[ "$("$S/status.sh" "$I" 2>/dev/null | wc -l)" -le 3 ]'
ev 02-x 8000 f; use 02-x 8000 null
ok "a row with no known cost: ≥" '[[ $(estado) == *" · ≥3.21 \$" ]]'
printf 'null\n[1]\n{"id":"01-x","sta' >> "$CLOZ_HOME/usage.jsonl"; printf '{bad\n\0\377' >> "$CLOZ_HOME/events.jsonl"
ok "half-written logs are skipped" '[[ $(estado) == *" · ≥3.21 \$" ]]'
ok "unreadable log: status still works" '[[ $(CLOZ_USAGE_LOG=$T estado) == "Estado: 0/2 listos"* ]]'

# a run that started and has no row (dead or killed worker, usage not recorded): unknown cost, not zero
rm "$CLOZ_HOME"/{usage,events}.jsonl
ev 01-x 1000 f; use 01-x 1001 1; ev 02-x 2000 f
ok "a run with no row: ≥" '[[ $(estado) == *" · ≥1.00 \$" ]]'

# --- the decision
rm "$CLOZ_HOME"/{usage,events}.jsonl
asked() { grep -l '^title: Feature f ' "$CLOZ_HOME"/decisions/*.md "$CLOZ_HOME"/decisions/done/*.md 2>/dev/null | wc -l; }
# spent <id> <ts> <usd>: a worker whose cost is already logged, then its report
spent() { mkdir -p "$CLOZ_DIR/meta"; echo "{\"id\":\"$1\",\"started\":$2,\"kind\":\"claude\"}" > "$CLOZ_DIR/meta/$1.json"
  ev "$1" "$2" f; use "$1" "$2" "$3"; printf 'STATUS: FAIL\nNOTES: n\n' > "$CLOZ_DIR/inbox/$1.md"; }
done_() { "$S/finish.sh" "$1" >"$T/out" 2>&1; }
spent a1 100 4; done_ a1
ok "under the limit: none" '[ "$(asked)" = 0 ]'
spent a2 200 7; CLOZ_FEATURE_USD=0 done_ a2
ok "0 = off" '[ "$(asked)" = 0 ]'
spent a3 300 0; CLOZ_USAGE_LOG=$T done_ a3
ok "unreadable log: finish still handles the report" '[ -f "$CLOZ_DIR/done/a3" ] && [ "$(asked)" = 0 ]'
spent a4 400 0; spent a5 500 0; done_ a4 & done_ a5; wait
ok "over the limit, concurrent finishes: exactly one" '[ "$(asked)" = 1 ]'
d=$(grep -l '^title: Feature f ' "$CLOZ_HOME"/decisions/*.md)
ok "amount, workers, nothing stopped" 'grep -qF "11.00 \$" "$d" && grep -q "5 workers" "$d" && grep -qi "nothing was stopped" "$d"'
ok "whenever, no default, keep going / stop" 'grep -qx "urgency: whenever" "$d" && grep -qx "default_if_ignored: none" "$d" && grep -q "^- keep going" "$d" && grep -q "^- stop launching tickets" "$d"'
"$S/decide.sh" answer "$(basename "$d" .md)" "keep going" >/dev/null 2>&1
spent a6 600 5; done_ a6
ok "once per feature, also after the answer" '[ "$(asked)" = 1 ]'
# its report is the handled one: the notice is filed although it has no row of its own
ev b1 100 h; use b1 100 12; mkdir -p "$CLOZ_DIR/meta"; echo '{"id":"a7","started":700,"kind":"claude"}' > "$CLOZ_DIR/meta/a7.json"
mkdir "$T/two"; echo "{\"windows\":[]}" > "$T/two/usage.json"
ev a7 701 h; printf 'STATUS: FAIL\nNOTES: n\n' > "$CLOZ_DIR/inbox/a7.md"; PI_CODING_AGENT_DIR=$T/two done_ a7
ok "finish of a run with no row still files the notice" 'grep -q "^title: Feature h has cost at least 12.00 " "$CLOZ_HOME"/decisions/*.md'

# --- a review of a ticket of another project is that project's run
git init -q "$T/other"
printf '#!/bin/sh\n"%s/emit.sh" worker.started "id=$3" "ticket=$4" feature=\npwd > "%s/at"; echo "$CLOZ_ORCH_DIR" >> "%s/at"\n' "$S" "$T" "$T" > "$T/spawner"; chmod +x "$T/spawner"
mkdir -p "$CLOZ_DIR/roots"; echo "$T/other" > "$CLOZ_DIR/roots/a8"
printf 'STATUS: DONE\nCHECKS: x\n' > "$CLOZ_DIR/inbox/a8.md"; CLOZ_SPAWN_CMD=$T/spawner done_ a8
ok "review spawned in the ticket's repo, state stays here" '[ "$(cat "$T/at")" = "$(printf "%s\n" "$T/other" "$CLOZ_DIR")" ]'
ok "its start names that project" '[ "$(jq -r "select(.id==\"a8-review\").project" "$CLOZ_HOME/events.jsonl")" = "$T/other" ]'
exit $fail
