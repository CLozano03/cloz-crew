#!/usr/bin/env bash
# The graph engine: several tickets of one feature at once, one state database (graph-engine/08). Run: tests/finish-graph-many.test.sh
. "$(dirname "$0")/finish-graph.setup.sh"
IDS="01-w 02-w 03-w 04-w"
# four tickets of feature b, their work done and reported. $1 = profile, $2 = tickets that write the same file differently
many() {
  fixture "$1"; local id p f
  for id in 02-w 03-w 04-w; do
    cp .scratch/b/issues/01-w.md .scratch/b/issues/$id.md; cp "$CLOZ_DIR/meta/01-w.json" "$CLOZ_DIR/meta/$id.json"
    p=$("$R/scripts/wt.sh" new b $id | tail -1); echo w > "$p/$id.txt"; report $id DONE
  done
  for id in ${2:-}; do echo $id > "$CLOZ_DIR/wt/$id/same"; done
}
fin() { "$R/scripts/finish.sh" "$1" >>"$W/out.$1" 2>&1 || echo "exit $? of $1" >> "$W/err"; }
together() { local id; for id in "$@"; do fin $id & done; wait; }
reviews() { local id; for id in $IDS; do report $id-review DONE; done; together $(printf '%s-review ' $IDS); }
in_b() { git cat-file -e "feat/b:$1" 2>/dev/null; }
times() { git log --format=%s feat/b | grep -c "^cloz: merge $1 into"; }
clean() { ! cat "$W"/err "$W"/out.* 2>/dev/null | grep -i 'locked\|index\.lock\|^exit \|cannot go on\|NOTIFY HUMAN'; }
all_merged() { local id; for id in $IDS; do [ "$(times $id)" = 1 ] && [ ! -e "$CLOZ_DIR/wt/$id.env" ] && [ ! -e "$CLOZ_DIR/review/$id" ] || return 1; done; }

once() ( # $1 = profile, $2 = run
  W=$T/once-$1-$2; many "$1"; together $IDS
  [ "$1" = tidy ] || reviews
  all_merged && clean
)
for k in tidy implement; do
  ok "$k: four tickets at once all end merged once, no locked database" "for i in 1 2; do once $k \$i || exit 1; done"
done

conflict() (
  W=$T/conflict-$1; many "$1" "03-w 04-w"; together $IDS
  [ "$1" = tidy ] || reviews
  "$R/scripts/finish.sh" --orphans >>"$W/out.orphans" 2>&1
  a=3; b=4; in_b 03-w.txt && { a=4; b=3; }
  for id in 01-w 02-w 0$b-w; do [ "$(times $id)" = 1 ] && [ ! -e "$CLOZ_DIR/wt/$id.env" ] || exit 1; done
  in_b 0$a-w.txt && exit 1
  [ -e "$CLOZ_DIR/wt/0$a-w.env" ] && [ -e "$CLOZ_DIR/review/0$a-w" ] &&
    [ $(( $(cat "$W"/out.* | grep -c '^NOTIFY HUMAN') + $(asked) )) = 1 ]
)
for k in tidy implement; do
  ok "$k: a real git conflict blocks that ticket with one question, the others merge" "conflict $k"
done

# Ticket 01-w's finish dies before its operation $3 while the other three go on; before the restart the world changes.
# $1 = report (its commit and review launch) | review (its merge). Returns 0 when finish was not killed any more.
# By default 1 operation in 3 (the four changes still rotate); CLOZ_TEST_FULL=1 cuts at every one.
cut() (
  [ -n "${CLOZ_TEST_FULL:-}" ] || [ $(($3 % 3)) = 1 ] || exit 1
  W=$T/cut-$1-$3; many implement; id=01-w
  [ $1 = report ] || { together $IDS; for i in $IDS; do report $i-review DONE; done; id=01-w-review; }
  others=(); for i in $IDS; do [ $i = 01-w ] || others+=($i${id#01-w}); done
  together "${others[@]}" &
  { CRASH_AT=$3 NODE_OPTIONS=--import=$R/tests/graph-crash.mjs "$R/scripts/finish.sh" $id >/dev/null 2>&1; rc=$?; } 2>/dev/null
  [ $rc = 137 ] || { wait; exit 0; }
  changes=(none fail drop relaunch); change=${changes[$(($3 % 4))]}; had=0; in_b w.txt && had=1
  case $change in
    fail) sleep 1.1; report 01-w FAIL; fin 01-w; : > "$W/out.01-w" ;; # versions are whole seconds; its question is due
    drop) "$R/scripts/wt.sh" drop 01-w --force >/dev/null 2>&1 ;;
    relaunch) mkdir -p "$CLOZ_DIR/panes"; echo p > "$CLOZ_DIR/panes/01-w" ;;
  esac
  # restarted as the orchestrator does it (the report again, then --orphans), while the others may still be running
  fin $id; "$R/scripts/finish.sh" --orphans >>"$W/out.orphans" 2>&1; wait
  if [ $1 = report ]; then
    for i in 02-w 03-w 04-w; do report $i-review DONE; fin $i-review; done
    [ $change != none ] || { report 01-w-review DONE; fin 01-w-review; }
  fi
  kind=$1 k=$3; bad() { echo "$kind: killed at $k ($change): $1" >> "$T/bad"; }
  for i in 02-w 03-w 04-w; do [ "$(times $i)" = 1 ] || bad "$i merged $(times $i) times"; done
  case $change in
    none) all_merged || bad "not all merged once" ;;
    *) [ "$(times 01-w)" = $had ] || bad "01-w merged after the change" ;;
  esac
  grep -hi 'database is locked\|index\.lock' "$W"/out.* "$W"/err >/dev/null 2>&1 && bad locked
  exit 1
)
for c in report review; do
  ok "one of four finishes killed mid-way ($c), the world changes, the others end the same" "sweep cut $c x && ! grep '^$c:' $T/bad 2>/dev/null"
done
exit $fail
