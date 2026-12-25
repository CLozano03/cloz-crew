#!/usr/bin/env bash
# Tests for emit.sh (dashboard event log) and its emission points. Isolated CLOZ_HOME, temp repo. Run: tests/emit.test.sh
unset CLOZ_PUSH_URL CLOZ_PUSH_DESKTOP # never a real alert from a test
set -uo pipefail
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export CLOZ_HOME=$T/home GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
E=$CLOZ_HOME/events.jsonl
cd "$T" && git init -q -b develop repo && cd repo && echo base > a.txt && git add . && git commit -qm init; . "$S/lib.sh"

"$S/emit.sh" x.test id=a2 'line=has "quotes" and = signs'; "$S/emit.sh" y.test id=b project=/other
ok "one valid JSON line per event"   '[ "$(wc -l < $E)" = 2 ] && jq -e ".type==\"x.test\" and .id==\"a2\" and .line==\"has \\\"quotes\\\" and = signs\" and (.ts|type)==\"number\"" <<<"$(sed -n 1p $E)" >/dev/null'
ok "project = repo root, override wins" '[ "$(jq -r .project <<<"$(sed -n 1p $E)")" = "$T/repo" ] && [ "$(jq -r .project <<<"$(sed -n 2p $E)")" = /other ]'
"$S/emit.sh" z.test v="$(head -c 2000 /dev/zero | tr '\0' a)"
ok "long values cut to 500"          '[ "$(tail -1 $E | jq -r ".v|length")" = 500 ]'
ok "no type or bad CLOZ_EVENTS never fail" '"$S/emit.sh"; CLOZ_EVENTS=/proc/nope/x "$S/emit.sh" a b=1; [ $? = 0 ]'

: > $E
p=$("$S/wt.sh" new f1 w1); echo work > "$p/b.txt"; "$S/wt.sh" merge w1 >/dev/null
ok "wt new/merge emit branch_created + merge_completed" '[ "$(jq -r .type $E | tr "\n" " ")" = "git.branch_created git.merge_completed " ]'
ok "event from a worktree still reports the main repo" '(cd "$p" && "$S/emit.sh" w.test) && [ "$(tail -1 $E | jq -r .project)" = "$T/repo" ]'
p2=$("$S/wt.sh" new f1 w2); p3=$("$S/wt.sh" new f1 w3); echo 2 > "$p2/c"; echo 3 > "$p3/c"; "$S/wt.sh" merge w2 >/dev/null; "$S/wt.sh" merge w3 >/dev/null
ok "conflict emits git.conflict"     'tail -1 $E | jq -e ".type==\"git.conflict\" and .id==\"w3\"" >/dev/null'

: > $E; export CLOZ_DIR
"$S/progress.sh" t1 SIGO "half way"
ok "progress emits worker.progress"  'jq -e ".type==\"worker.progress\" and .state==\"SIGO\" and .line==\"half way\"" $E >/dev/null'
"$S/queue.sh" add "$T/repo" implement tdd q1 /dev/null "budget" >/dev/null
ok "queue add emits worker.queued"   'tail -1 $E | jq -e ".type==\"worker.queued\" and .id==\"q1\" and .project==\"$T/repo\"" >/dev/null'
printf 'STATUS: FAIL\nnope\n' > "$CLOZ_DIR/inbox/f1.md"; (cd "$T/repo"; CLOZ_AUTO_REVIEW=0 "$S/finish.sh" f1 >/dev/null 2>&1)
ok "finish FAIL emits worker.failed" 'tail -1 $E | jq -e ".type==\"worker.failed\" and .status==\"FAIL\"" >/dev/null'
(cd "$T/repo"; CLOZ_AUTO_REVIEW=0 "$S/finish.sh" f1 >/dev/null 2>&1)
ok "same report version emits once"  '[ "$(grep -c worker.failed $E)" = 1 ]'
d=$("$S/decide.sh" new --from w9 --title T --opt "a: x" --opt "b: y" 2>/dev/null | tail -1)
ok "decide new emits decision.opened" 'tail -1 $E | jq -e ".type==\"decision.opened\" and .worker==\"w9\"" >/dev/null'
[ $fail = 0 ]
