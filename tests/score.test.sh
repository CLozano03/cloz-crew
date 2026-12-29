#!/usr/bin/env bash
# Tests for scripts/score.py (cloz-usage-log score). Run: tests/score.test.sh
set -euo pipefail
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null; mkdir -p "$CLOZ_HOME" "$T/p/.scratch/g/issues"; now=$(date +%s)
g() { git -C "$T/p" -c user.name=t -c user.email=t@t "$@" >/dev/null; }
g init -b main; g commit --allow-empty -m base
started() { echo "{\"type\":\"worker.started\",\"project\":\"$1\",\"id\":\"$2\",\"ts\":$3}" >> "$CLOZ_HOME/events.jsonl"
  echo "{\"id\":\"$2\",\"started\":$3,\"tokens\":{\"cost_usd\":$4}}" >> "$CLOZ_HOME/usage.jsonl"; }
merged() { echo "{\"type\":\"git.merge_completed\",\"project\":\"$1\",\"feature\":\"f\",\"id\":\"$2\",\"ts\":$now}" >> "$CLOZ_HOME/events.jsonl"; }
for i in 01-a 02-b 03-c; do
  g checkout -b "$i"; echo "$i" > "$T/p/$i"; g add "$i"; g commit -m "work $i"; g checkout main; g merge --no-ff -m "cloz: merge $i into feat/f" "$i"
  started "$T/p" "$i" $((now - 5000)) 1; merged "$T/p" "$i"; done
started "$T/p" 04-fix-a $((now - 4000)) 1; merged "$T/p" 04-fix-a  # a fix: its cost counts, it is not one more ticket
started "$T/p" 01-a-review $((now - 4000)) null                    # unknown cost
started "$T/q" 01-a $((now - 9000)) 7; merged "$T/q" 01-a          # same id in another project
started "$T/p" 09-old $((now - 90 * 86400)) 50                     # outside the window
echo 'cut {"by a kill' >> "$CLOZ_HOME/events.jsonl"
g revert --no-edit "$(git -C "$T/p" rev-parse 01-a)"               # 01-a undone by git
echo '**Redoes:** f/02-b' > "$T/p/.scratch/g/issues/01-x.md"      # 02-b redone by a later ticket
out=$("$S/usage-log.sh" score); echo "$out"
is() { [ "$(awk -v p="$1" '$1==p{print $2,$3,$4,$5,$7}' <<<"$out")" = "$2" ] || { echo "FAIL $1: wanted $2"; exit 1; }; }
is p "3 2 4.00 4.00 1"; is q "1 0 7.00 7.00 0"
grep -q 'redone: f/01-a' <<<"$out" && grep -q 'redone: f/02-b' <<<"$out"
echo "ok score"
