#!/usr/bin/env bash
# queue.sh drain: the real queue and decision commands, temp state, fake spawn command. No herdr needed.
set -uo pipefail
. "$(dirname "$0")/env.sh"
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HOME=$T CLOZ_HOME=$T/home; unset CLOZ_ORCH_DIR CLOZ_ANY_TICKET; mkdir -p "$CLOZ_HOME"; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
git init -q "$T/a"; git init -q "$T/b"; : > "$T/t.md"; cd "$T/a" || exit 1
# stub: logs "id repo any"; exit code from $T/rc-<id> (default 0)
printf '#!/usr/bin/env bash\necho "$3 $(basename "$PWD") ${CLOZ_ANY_TICKET:-0}" >> "$SPAWNS"; sleep "${STUB_SLEEP:-0}"; exit $(cat "$HOME/rc-$3" 2>/dev/null || echo 0)\n' > "$T/stub"; chmod +x "$T/stub"
export CLOZ_SPAWN_CMD=$T/stub SPAWNS=$T/spawns
Q=$CLOZ_HOME/queue D=$CLOZ_HOME/decisions
reset() { rm -rf "$Q" "$D" "$T"/rc-*; : > "$SPAWNS"; }
add() { (cd "$T/${2:-a}" && "$S/queue.sh" add "$T/${2:-a}" implement tdd "$1" "$T/t.md" blocked >/dev/null); }
age() { local f; f=$(ls "$Q"/*-"$1".json); jq -c '.t-=90000' "$f" > "$f.x" && mv "$f.x" "$f"; }
older() { mv "$Q"/*-"$1".json "$Q/1000000000-$1.json"; } # entries drain in file-name (time) order
drain() { out=$("$S/queue.sh" drain "$@" 2>&1); }
queued() { ls "$Q"/*-"$1".json >/dev/null 2>&1; }
ids() { cut -d' ' -f1 "$SPAWNS" | tr '\n' ' '; }
ndec() { find "$D" -maxdepth 1 -name '*.md' 2>/dev/null | wc -l; }
answer() { "$S/decide.sh" answer "$(basename "$(ls "$D"/*.md | head -1)" .md)" "$1" >/dev/null 2>&1; }

# older() renames entries, so check the name `add` gives: its add time (`t`, read from the clock just before)
reset; add q1; f=$(ls "$Q"/*-q1.json); n=${f##*/}; late=$((${n%%-*} - $(jq .t "$f")))
ok "an entry is named by its add time" '[ $late = 0 ] || [ $late = 1 ]'
older q1; add q2; add other b; drain --auto
ok "auto drain: own project only, oldest first" '[ "$(ids)" = "q1 q2 " ] && queued other'
ok "auto drain: one short line" '[ "$out" = "Queue: launched q1, q2" ]'
drain
ok "manual drain covers every project" '[ "$(ids)" = "q1 q2 other " ] && ! queued other'
drain --auto; ok "nothing to launch: silent" '[ -z "$out" ]'

reset; add q1; older q1; add q2; echo 5 > "$T/rc-q1"; drain --auto
ok "stops at the first block, keeps both" '[ "$(ids)" = "q1 " ] && queued q1 && queued q2 && [ -z "$out" ] && [ "$(ndec)" = 0 ]'

reset; for i in c1 c2 c3; do add $i; done
STUB_SLEEP=0.3 "$S/queue.sh" drain >/dev/null 2>&1 & STUB_SLEEP=0.3 "$S/queue.sh" drain --auto >/dev/null 2>&1; wait
ok "two drains at once launch each entry once" '[ "$(cut -d" " -f1 "$SPAWNS" | sort | tr "\n" " ")" = "c1 c2 c3 " ]'

reset; add old; age old; older old; add new; drain --auto; drain --auto
ok "older than 24 h: not launched, one decision, the rest goes on" '[ "$(ids)" = "new " ] && queued old && [ "$(ndec)" = 1 ]'
drain; ok "manual drain names what it skipped for age" 'echo "$out" | grep -q "^skipped (older than 24 h.*old"'
answer launch; drain --auto
ok "answer launch: launched" '[ "$(ids)" = "new old " ] && ! queued old'
reset; add old; age old; drain --auto; answer "remove"; drain --auto
ok "answer remove: removed, never launched" '! queued old && [ -z "$(ids)" ]'

reset; add bad; older bad; add good; echo 1 > "$T/rc-bad"; drain --auto; drain --auto
ok "other failure: stays, one decision, no retry loop, others launch" '[ "$(ids)" = "bad good " ] && queued bad && [ "$(ndec)" = 1 ]'
drain; ok "manual drain may retry, no second decision" '[ "$(ids)" = "bad good bad " ] && [ "$(ndec)" = 1 ]'
rm "$T/rc-bad"; answer retry; drain --auto
ok "answer retry: launched" '[ "$(ids)" = "bad good bad bad " ] && ! queued bad'
reset; add bad; echo 1 > "$T/rc-bad"; drain --auto; answer remove; drain --auto
ok "answer remove on a failure: removed" '! queued bad && [ "$(ids)" = "bad " ]'

reset; CLOZ_ANY_TICKET=1 add r1-review; drain --auto
ok "queued review keeps its ticket-gate escape" 'grep -qx "r1-review a 1" "$SPAWNS"'

# finish.sh launches reviews under a per-task lock and drops the queued copy: the drain must wait for it, then see it gone
reset; O=$T/orch; mkdir -p "$O/briefs" "$O/locks"; : > "$O/briefs/r2-review.md"
"$S/queue.sh" add "$T/a" review code-review r2-review "$O/briefs/r2-review.md" blocked >/dev/null
# the holder lets go once the drain's `flock` waits on the lock, or the drain ends, or after 5 s
waiting() { local p; for p in $(pgrep -x flock); do [ "/proc/$p/fd/3" -ef "$O/locks/r2" ] && return; done; return 1; }
( flock 8; : > "$O/held"; i=0; until waiting || ((++i > 100)) || [ -e "$O/drained" ]; do sleep 0.05; done
  rm -f "$Q"/*-r2-review.json ) 8>"$O/locks/r2" &
until [ -e "$O/held" ]; do sleep 0.01; done; drain --auto; : > "$O/drained"; wait
ok "a review being launched by finish.sh is not launched again" '[ -z "$(ids)" ] && [ -z "$out" ]'
# cross-project: A queues work into repo B (CLOZ_ORCH_DIR = the orchestrator's state dir)
reset; A=$CLOZ_HOME/a-1 B=$CLOZ_HOME/b-2
printf '#!/usr/bin/env bash\necho "$3 $(basename "$PWD") ${CLOZ_ORCH_DIR##*/}" >> "$SPAWNS"; exit $(cat "$HOME/rc-$3" 2>/dev/null || echo 0)\n' > "$T/stub2"; chmod +x "$T/stub2"
xadd() { (cd "$T/b" && CLOZ_ORCH_DIR=$A "$S/queue.sh" add "$T/b" implement tdd "$1" "$T/t.md" blocked >/dev/null); }
xdrain() { out=$(cd "$T/$1" && CLOZ_ORCH_DIR=$2 CLOZ_SPAWN_CMD=$T/stub2 "$S/queue.sh" drain --auto 2>&1); }
xadd x1; xdrain b "$B"; ok "queued by A into B: B leaves it alone" '[ -z "$(ids)" ] && queued x1'
xdrain a "$A"; ok "queued by A into B: A launches it in B, report back to A" '[ "$(cat "$SPAWNS")" = "x1 b a-1" ]'
reset; xadd x2; age x2; xdrain a "$A"
ok "its decision is filed where A sees it" 'grep -qx "project: a" "$D"/*.md'
reset; add o1; f=$(ls "$Q"/*.json); jq -c 'del(.dir)' "$f" > "$f.x" && mv "$f.x" "$f"; drain --auto
ok "old entry without state dir: its repo launches it" '[ "$(ids)" = "o1 " ]'

reset; add old; age old; drain --auto; answer "not today"; drain --auto; drain --auto
ok "free-text answer: asked once more, not launched" '[ -z "$(ids)" ] && queued old && [ "$(ndec)" = 1 ] && grep -q "not today" "$D"/*.md'
answer remove; drain --auto; ok "answer to the second question is carried out" '! queued old'
reset; : > "$T/g.md"; (cd "$T/a" && "$S/queue.sh" add "$T/a" implement tdd g1 "$T/g.md" blocked >/dev/null); rm "$T/g.md"
drain --auto; ok "ticket file gone: the auto drain says it drops the entry" '[ "$out" = "Queue: dropped g1 (ticket file is gone)" ] && ! queued g1 && [ -z "$(ids)" ]'
drain --auto; ok "... once" '[ -z "$out" ]'
: > "$T/g.md"; (cd "$T/a" && "$S/queue.sh" add "$T/a" implement tdd g2 "$T/g.md" blocked >/dev/null); rm "$T/g.md"
drain; ok "manual drain says what it drops" 'echo "$out" | grep -qx "drop g2: ticket file is gone"'
exit $fail
