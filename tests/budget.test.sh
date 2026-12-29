#!/usr/bin/env bash
# cloz-budget from outside, on a throwaway HOME. No network: "live" is usage-now's own fresh cache. Run: tests/budget.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
unset BLOCK_PCT BLOCK_PCT_7D PI_CODING_AGENT_DIR; export HOME=$T/h CLOZ_HOME=$T/state; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; printf '     rc=%s out=%s\n' "${rc:-}" "${out:-}"; fail=1; fi; }
C=$HOME/.claude/projects/p; P=$HOME/.pi/agent/sessions/p; mkdir -p "$C" "$P" "$CLOZ_HOME" "$HOME/.config/cloz"
conf() { printf '%s\n' WINDOW_HOURS=5 LIMIT=0 BLOCK_AT=0.9 W_haiku=1 W_sonnet=3 W_opus=15 K_in=1 K_cache_write=1.25 K_cache_read=0.1 K_out=5 "$@" > "$HOME/.config/cloz/budget.conf"; }
now=$(date -u +%Y-%m-%dT%H:%M:%S.000Z); old=$(date -u -d '-6 hours' +%Y-%m-%dT%H:%M:%S.000Z)
cl() { # id model ts in cw cr out
  printf '{"type":"assistant","timestamp":"%s","message":{"id":"%s","model":"%s","usage":{"input_tokens":%s,"cache_creation_input_tokens":%s,"cache_read_input_tokens":%s,"output_tokens":%s}}}\n' "$3" "$1" "$2" "$4" "$5" "$6" "$7"; }
pim() { # id model ts in cw cr out
  printf '{"type":"message","id":"%s","timestamp":"%s","message":{"role":"assistant","model":"%s","usage":{"input":%s,"cacheWrite":%s,"cacheRead":%s,"output":%s}}}\n' "$1" "$3" "$2" "$4" "$5" "$6" "$7"; }
run() { out=$("$S/budget.sh" "$@" 2>"$T/err"); rc=$?; err=$(cat "$T/err"); }
logs() { rm -f "$C"/* "$P"/*; }
live() { printf '{"at":1,"p5h":%s,"r5h":"x","p7d":%s,"r7d":"x"}\n' "$1" "$2" > "$CLOZ_HOME/usage-live.json"; }
cached() { printf '{"at":%s,"windows":[{"label":"5-hour","percent":%s},{"label":"7-day","percent":99}]}' $(( ($(date +%s) - $2 * 60) * 1000 )) "$1" > "$HOME/.pi/agent/usage.json"; }
nousage() { rm -f "$CLOZ_HOME/usage-live.json" "$HOME/.pi/agent/usage.json"; }

conf; nousage
run; ok "no usage: line and plan unknown" '[ $rc = 0 ] && [ "$out" = "used=0 units/5h (claude=0 pi=0) · plan unknown · LIMIT off" ]'
# haiku (100+100+100+100 kinds: 100+125+10+500=735)*1, sonnet 100 in*3=300, opus 100 out*5*15=7500
{ cl a claude-haiku "$now" 100 100 100 100; cl b claude-sonnet "$now" 100 0 0 0; } > "$C/s.jsonl"
pim c claude-opus "$now" 0 0 0 100 > "$P/s.jsonl"
run; ok "weighting per model and token kind, both log formats" '[[ $out == "used=8535 units/5h (claude=1035 pi=7500)"* ]]'
logs; { cl a sonnet "$now" 999 0 0 0; cl a sonnet "$now" 100 0 0 0; cl b sonnet "$now" 10 0 0 0; } > "$C/s.jsonl"
{ pim c sonnet "$now" 100 0 0 0; pim c sonnet "$now" 100 0 0 0; echo '{"type":"session"}'; } > "$P/s.jsonl"
run; ok "duplicate ids count once, the last one" '[[ $out == *"(claude=330 pi=300)"* ]]'
logs; { cl a sonnet "$old" 100 0 0 0; cl b sonnet "$now" 10 0 0 0; } > "$C/s.jsonl"; cl z sonnet "$now" 1000 0 0 0 > "$C/stale.jsonl"; touch -d '-7 hours' "$C/stale.jsonl"
run; ok "time window: old entries and old files are out" '[[ $out == *"(claude=30 pi=0)"* ]]'

logs; cl a sonnet "$now" 300 0 0 0 > "$C/s.jsonl" # 900 units
conf LIMIT=1000; run --check
ok "units at BLOCK_AT of LIMIT: exit 3" '[ $rc = 3 ] && [[ $out == *"90% of LIMIT=1000" ]] && [ "$err" = "BUDGET BLOCK: units >= 0.9 of LIMIT. Use cloz-spawn --force to override." ]'
run; ok "without --check the block only prints: exit 0" '[ $rc = 0 ] && [ -z "$err" ]'
conf LIMIT=1001; run --check; ok "units just under: exit 0" '[ $rc = 0 ]'

conf; live 90 10; run --check
ok "live 5h at BLOCK_PCT: exit 3" '[ $rc = 3 ] && [[ $out == *"plan 5h=90.0% 7d=10.0% (live)"* ]] && [[ $err == *"plan 5h 90% >= 90%."* ]]'
live 10 95.5; run --check
ok "live 7d at BLOCK_PCT_7D: exit 3" '[ $rc = 3 ] && [[ $err == *"plan 7d 95.5% >= 95%."* ]]'
live 95 96; run --check
ok "both windows are reported" '[[ $err == *"plan 5h 95% >= 90%; plan 7d 96% >= 95%."* ]]'
live 89.9 94; run --check; ok "live under both: exit 0" '[ $rc = 0 ]'
cached 99 0; run --check
ok "live wins over cached" '[ $rc = 0 ] && [[ $out == *"(live)"* ]]'
rm "$CLOZ_HOME/usage-live.json"; run --check
ok "cached 5h blocks, no 7d" '[ $rc = 3 ] && [[ $out == *"plan 5h=99.0% (cached)"* ]] && [[ $err != *7d* ]]'
cached 99 31; run --check
ok "stale cache is unknown: exit 0" '[ $rc = 0 ] && [[ $out == *"plan unknown"* ]]'
conf USAGE_MAX_AGE_MIN=60; run --check; ok "USAGE_MAX_AGE_MIN from the config" '[ $rc = 3 ]'

live 50 50; conf BLOCK_PCT=40 BLOCK_PCT_7D=40; run --check; ok "config sets the thresholds" '[ $rc = 3 ]'
BLOCK_PCT=60 BLOCK_PCT_7D=60 run --check; ok "env overrides the config" '[ $rc = 0 ]'
conf; BLOCK_PCT=50 run --check; ok "env overrides the default" '[ $rc = 3 ]'

nousage; conf 'base=500' 'LIMIT=$((base * 2))' 'BLOCK_AT="$(echo 0.9)"' '[ -n "$HOME" ] && W_sonnet=$((1+2))'; run --check
ok "config values that need a shell" '[ $rc = 3 ] && [[ $out == *"LIMIT=1000" ]]'
rm "$HOME/.config/cloz/budget.conf"; run --check; ok "no config file: not a pass" '[ $rc != 0 ]'

# Bad input: never a pass, never a silent loss.
conf LIMIT=1000; logs
{ cl a sonnet "$now" 200 0 0 0; echo '{broken'; echo '[1]'; echo '{"type":"assistant","message":"x"}'; cl b sonnet "$now" 100 0 0 0; printf '{"type":"assis'; } > "$C/s.jsonl"
cl c sonnet "$now" 10 0 0 0 > "$C/t.jsonl"
run --check
ok "malformed and half-written lines: the rest still counts and blocks" '[ $rc = 3 ] && [[ $out == *"(claude=930 pi=0)"* ]]'
ok "skipped lines are said, the block stays last" '[[ $err == "warning: 4 unreadable session line(s) skipped"* ]] && [[ $(tail -1 <<<"$err") == "BUDGET BLOCK:"* ]]'
logs; for v in 'BLOCK_PCT=90%' 'BLOCK_PCT=high' 'W_opus=' 'LIMIT=1e' 'BLOCK_AT=x'; do
  conf LIMIT=1000 "$v"; live 99 10; run --check; ok "bad config value $v: not a pass" '[ $rc != 0 ]'; done
conf; live null 10; run --check; ok "live usage without a number: not a pass" '[ $rc != 0 ]'
live 10 null; run --check; ok "live 7d without a number: not a pass" '[ $rc != 0 ]'

# budget-watch: its decision closes when usage is known to be back under the limit, so the next limit is told again.
D=$CLOZ_HOME/decisions; git init -q "$T/one"; git init -q "$T/two"; conf
watch() { out=$(cd "$T/$1" && "$S/budget-watch.sh" 2>&1); rc=$?; }
open() { grep -ls '^title: Usage limit reached' "$D"/*.md | wc -l; }
live 10 99; watch one; watch one
ok "over the limit: one decision" '[ "$(open)" = 1 ]'
(cd "$T/one" && "$S/decide.sh" new --from w --title "Usage limit reached: which plan?" --opt "A: x" --opt "B: y") >/dev/null
nousage; watch two; ok "usage unknown: it stays open" '[ "$(open)" = 2 ]'
cached 10 1; watch two; ok "7d limit, 7d unknown: it stays open" '[ "$(open)" = 2 ]'
live 10 10; watch two
ok "back under, seen from another project: closed and said why, a worker question stays" '[ "$(open)" = 1 ] && grep -q "^answer: closed by cloz" "$D"/done/*budget-watch*.md && [[ $out == *"no longer needed"* ]]'
watch two; ok "nothing to close: silent" '[ -z "$out" ]'
live 95 10; watch one; ok "the next limit is told again" '[[ $out == "!! "* ]] && ls "$D"/*budget-watch*.md >/dev/null'
nousage; cached 10 1; watch one; ok "5h limit: a cached reading is enough to close it" '[[ $out == *"no longer needed"* ]] && [ "$(open)" = 1 ]'
exit $fail
