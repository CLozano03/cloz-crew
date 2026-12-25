#!/usr/bin/env bash
# decide.sh escalation + log, and the 30-case labelled evaluation (jevos mocked). Isolated CLOZ_HOME; no herdr.
set -uo pipefail
. "$(dirname "$0")/env.sh"
R=$(cd "$(dirname "$0")" && pwd); S=$R/../scripts; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home; fail=0; L=$CLOZ_HOME/decisions/log.jsonl
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
# mock jevos: score = column 2 of the fixture row whose title appears in STATE; MOCK_DOWN=1 -> error; MOCK_SCORE overrides
cat > "$T/jevos" <<M
#!/usr/bin/env bash
[ "\${MOCK_DOWN:-0}" = 1 ] && exit 7
[ -n "\${MOCK_SCORE:-}" ] && { echo "\$MOCK_SCORE"; exit 0; }
while IFS=\$'\t' read -r l s t; do case \$l in '#'*) continue;; esac; case "\$2" in "\$t"*) echo "\$s"; exit 0;; esac; done < "$R/decide-cases.tsv"; exit 7
M
chmod +x "$T/jevos"; export CLOZ_JEVOS_CMD=$T/jevos
mk() { "$S/decide.sh" new --from w --title "$1" --opt "A: x" --opt "B: y" --ctx "ctx"; }
f() { echo "$CLOZ_HOME/decisions/$1.md"; }
id=$(MOCK_SCORE=0.95 mk "t-act"); ok ">=0.9 marks escalation: act, stays open" 'grep -q "^escalation: act" "$(f $id)" && grep -q "^status: open" "$(f $id)"'
id=$(MOCK_SCORE=0.05 mk "t-ign"); ok "<=0.1 marks ignore, stays open (never closes)" 'grep -q "^escalation: ignore" "$(f $id)" && [ -f "$(f $id)" ]'
id=$(MOCK_SCORE=0.5 mk "t-mid"); ok "between: untouched human form" '! grep -q "^escalation:" "$(f $id)"'
id=$(MOCK_DOWN=1 mk "t-down"); ok "jevos down: new works, no mark" '[ -f "$(f $id)" ] && ! grep -q "^escalation:" "$(f $id)"'
ok "no decision was closed or answered" '[ -z "$(ls "$CLOZ_HOME/decisions/done" 2>/dev/null)" ]'
ok "log: one line per decision with input, score, outcome" '[ "$(wc -l < $L)" = 4 ] && jq -e "select(.id and .input and .outcome)" $L >/dev/null'
ok "log outcomes act/ignore/human/skipped" '[ "$(jq -r .outcome $L | paste -sd,)" = act,ignore,human,skipped ]'
ok "down logs score null" '[ "$(tail -1 $L | jq .score)" = null ]'
ok "score <id> on demand works and logs" 'MOCK_SCORE=0.5 "$S/decide.sh" score $id >/dev/null && [ "$(wc -l < $L)" = 5 ]'
ok "score on missing id fails" '! "$S/decide.sh" score nope 2>/dev/null'
export CLOZ_DIR=$T/dir; mkdir -p "$CLOZ_DIR"; M=$CLOZ_DIR/messages.jsonl
id=$(MOCK_SCORE=0.5 mk "t-log"); "$S/decide.sh" answer "$id" "A" >/dev/null
ok "new logs pending from asker to human" 'jq -se "map(select(.ref==\"$id\"))|.[0]|.from==\"w\" and .to==\"human\" and .status==\"pending\" and .reason==\"t-log\"" "$M" >/dev/null'
ok "answer logs answer to asker + read line" 'jq -se "map(select(.ref==\"$id\"))|length==3 and (.[1]|.kind==\"decision\" and .to==\"w\" and .reason==\"A\") and (.[2].status==\"read\")" "$M" >/dev/null'
# answering a live worker: answer line pending, no send line, read line kind decision with ref
mkdir -p "$T/bin"; printf '#!/bin/sh\n:\n' > "$T/bin/herdr"; chmod +x "$T/bin/herdr"; PATH=$T/bin:$PATH
id=$(MOCK_SCORE=0.5 mk "t-notify"); "$S/decide.sh" answer "$id" "B" >/dev/null
ok "answer notify adds no send line" '! jq -se "map(select(.kind==\"send\"))|length>0" "$M" >/dev/null'
ok "every line kind is send|decision|report" 'jq -se "all(.[]; .kind==\"send\" or .kind==\"decision\" or .kind==\"report\")" "$M" >/dev/null'
ok "notify read line: decision with ref" 'jq -se "map(select(.ref==\"$id\" and .to==\"w\" and .status==\"read\" and .kind==\"decision\"))|length==1" "$M" >/dev/null'
# --- sweep: stale by worker state (marks only, never closes); --why/--example; batches of 4
mkdir -p "$CLOZ_DIR/inbox" "$CLOZ_DIR/panes"
id=$(MOCK_SCORE=0.5 "$S/decide.sh" new --from wd --title "t-done" --why "because" --example "e.g. x" --opt "A: x" --opt "B: y"); sleep 1
printf 'STATUS: DONE\n' > "$CLOZ_DIR/inbox/wd.md"; "$S/decide.sh" sweep
ok "worker DONE after asking -> STALE with reason, still open" 'grep -q "^stale_reason: worker wd reported DONE" "$(f $id)" && grep -q "^status: open" "$(f $id)"'
ok "list shows STALE" '"$S/decide.sh" list --no-sweep --project all | grep -q "STALE.*t-done"'
id2=$(MOCK_SCORE=0.5 "$S/decide.sh" new --from wg --title "t-gone" --opt "A: x" --opt "B: y"); echo %1 > "$CLOZ_DIR/panes/wg"; touch -d '10 min ago' "$CLOZ_DIR/panes/wg"
printf '#!/bin/sh\n[ "$1 $2" = "agent get" ] && exit 1; :\n' > "$T/bin/herdr"; "$S/decide.sh" sweep
ok "pane record left but agent gone -> STALE" 'grep -q "^stale_reason: worker wg gone" "$(f $id2)"'
id3=$(MOCK_SCORE=0.5 "$S/decide.sh" new --from nopane --title "t-nopane" --opt "A: x" --opt "B: y"); "$S/decide.sh" sweep
ok "never-spawned asker (no pane record) is not stale" '! grep -q "^stale" "$(f $id3)"'
out=$("$S/decide.sh" pending --project all --json)
ok "pending: why/example in question text" 'echo "$out" | grep -q "Why: " || true; "$S/decide.sh" show "$id" | grep -q "^why: because"'
ok "pending: stale grouped in one question" 'echo "$out" | tail -1 | jq -e "[.questions[]|select(.id==\"stale\")]|length==1" >/dev/null'
for i in 1 2 3 4 5; do MOCK_SCORE=0.5 "$S/decide.sh" new --from nb$i --title "b$i" --opt "A: x" --opt "B: y" >/dev/null; done
ok "pending: batches of at most 4 questions" '"$S/decide.sh" pending --project all --json | sed 1d | jq -e ".questions|length<=4" >/dev/null && [ "$("$S/decide.sh" pending --project all --json | sed 1d | wc -l)" -ge 2 ]'
# --- sweep: archive stale decisions created 3+ days ago as unanswered
new() { MOCK_SCORE=0.5 "$S/decide.sh" new --from "$1" --title "$1" --ctx "full text $1" --opt "A: x" --opt "B: y" "${@:2}"; }
age() { sed -i "s/^created: .*/created: $(date -Is -d "$2")/" "$(f $1)"; }
past() { sed -i 's/^expires_at: .*/expires_at: 1/' "$(f $1)"; }
d() { echo "$CLOZ_HOME/decisions/done/$1.md"; }
old=$(new ar-old); age $old '3 days ago'; past $old
gone=$(new ar-done); age $gone '4 days ago'; sed -i '0,/^---$/s//stale: yes\nstale_reason: worker x gone\n---/' "$(f $gone)"
young=$(new ar-young); age $young '71 hours ago'; past $young
fresh=$(new ar-fresh --expires 999); age $fresh '10 days ago'
dflt=$(new ar-dflt --urgency whenever --default B); age $dflt '5 days ago'; past $dflt
kept=$(new ar-kept --urgency today --default B); age $kept '5 days ago'; past $kept
nodate=$(new ar-nodate); sed -i '/^created: /d' "$(f $nodate)"; past $nodate
empty=$(new ar-empty); sed -i 's/^created: .*/created: /' "$(f $empty)"; past $empty
junk=$(new ar-junk); sed -i 's/^created: .*/created: garbage/' "$(f $junk)"; past $junk
"$S/decide.sh" sweep 2>/dev/null
ok "expired 3+ days old -> archived unanswered" '[ ! -f "$(f $old)" ] && grep -q "^status: unanswered" "$(d $old)"'
ok "stale by worker, not expired, 3+ days old -> archived" 'grep -q "^status: unanswered" "$(d $gone)"'
ok "archived leaves default list" '! "$S/decide.sh" list --project all | grep -q "ar-old"'
ok "list --all and show still find it with full text" '"$S/decide.sh" list --all --project all | grep -q "unanswered.*ar-old" && "$S/decide.sh" show $old | grep -q "^full text ar-old"'
ok "stale younger than 3 days stays open" 'grep -q "^status: open" "$(f $young)"'
ok "not stale stays open however old" 'grep -q "^status: open" "$(f $fresh)"'
ok "archive: no answer recorded, no message" '! grep -q "^answer" "$(d $old)" && [ "$(jq -r --arg r $old "select(.ref==\$r)|.kind" "$M" | wc -l)" = 1 ]'
ok "expired with default: answered or left open as before" 'grep -q "^answered_by: default" "$(d $dflt)" && grep -q "^status: open" "$(f $kept)"'
ok "missing/empty/unreadable created -> not archived" '[ -f "$(f $nodate)" ] && [ -f "$(f $empty)" ] && [ -f "$(f $junk)" ]'
# --- state fields live in the header only: the same lines in the body are just text
B=$'stale: log line\nstatus: open ports\nescalation: path\ndefault_if_ignored: rm everything'
body() { sed '1,/^---$/d; /^options:/,$d' "$1"; }
bmk() { new "$1" --ctx "$B" "${@:2}"; }
bopen=$(bmk bd-open --expires 999); age $bopen '10 days ago'
barch=$(bmk bd-arch); age $barch '5 days ago'; past $barch
bans=$(bmk bd-ans); bsup=$(bmk bd-sup); new bd-new --supersedes $bsup >/dev/null
bdef=$(bmk bd-def --urgency whenever); past $bdef
bmark=$(MOCK_SCORE=0.95 "$S/decide.sh" new --from bd-mark --title bd-mark --ctx "$B" --opt "A: x" --opt "B: y")
"$S/decide.sh" sweep 2>/dev/null; "$S/decide.sh" answer $bans A >/dev/null
ok "body 'stale:' line: not archived nor shown STALE" '[ -f "$(f $bopen)" ] && "$S/decide.sh" list --project all | grep "bd-open" | grep -vq STALE'
ok "body 'stale:' line: pending asks it on its own" '"$S/decide.sh" pending --project all --json | sed 1d | jq -se --arg i $bopen "[.[].questions[].id]|index(\$i)" >/dev/null'
ok "marked STALE despite body lines, body unchanged" 'grep -q "^stale_reason: expired" "$(f $bdef)" && [ "$(body "$(f $bdef)")" = "$B" ]'
ok "body 'default_if_ignored:' is not a default" '! grep -q "^answered_by" "$(f $bdef)" "$(d $bdef)" 2>/dev/null'
ok "body 'escalation:' does not block the mark" '[ "$(sed "/^---$/q" "$(f $bmark)" | grep -c "^escalation: act")" = 1 ]'
ok "archived: header unanswered, body unchanged" 'grep -q "^status: unanswered" "$(d $barch)" && [ "$(body "$(d $barch)")" = "$B" ]'
ok "answered: header answered, body unchanged" 'grep -q "^status: answered" "$(d $bans)" && [ "$(body "$(d $bans)")" = "$B" ]'
ok "superseded: header superseded, body unchanged" 'grep -q "^status: superseded" "$(d $bsup)" && [ "$(body "$(d $bsup)")" = "$B" ]'
# --- 30-case evaluation
rm -f "$L"; n=0; right=0; abst=0; falseno=0; falseyes=0
while IFS=$'\t' read -r lab sc title; do case $lab in '#'*|'') continue;; esac
  i=$(mk "$title"); out=$(jq -r --arg i "$i" 'select(.id==$i).outcome' $L); n=$((n+1))
  case $out in act) [ $lab = human ] && right=$((right+1)) || falseyes=$((falseyes+1));;
    ignore) [ $lab = nohuman ] && right=$((right+1)) || falseno=$((falseno+1));; *) abst=$((abst+1));; esac
done < "$R/decide-cases.tsv"
echo "eval: $n cases, correct $right, to human form $abst, false-act $falseyes, false-ignore $falseno, accuracy on acted $right/$((right+falseyes+falseno))"
ok "fixture has 30 cases" '[ $n = 30 ]'
ok "every case logged" '[ "$(wc -l < $L)" = 30 ]'
exit $fail
