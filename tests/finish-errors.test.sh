#!/usr/bin/env bash
# finish.sh when something is wrong (ts-flow/03): nothing unreadable or failing is taken as approved. Run: tests/finish-errors.test.sh
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/review-merge.setup.sh"

tk 01-a; work 01-a; rep 01-a-review DONE
: > "$CLOZ_DIR/review/01-a"; sed -i '/^Commit: /d' "$CLOZ_DIR/briefs/01-a-review.md"; fin 01-a-review
ok "empty review record and no briefed commit: not merged, reviewed again" '! merged 01-a && [ -d "$p" ] && [ "$(n)" = 2 ]'

tk 02-c; work 02-c; echo left > "$p/left.txt"; lock=$(git -C "$p" rev-parse --absolute-git-dir)/index.lock; : > "$lock"; rep 02-c-review DONE; fin 02-c-review
ok "git fails on approval: not merged, says why" '! merged 02-c && [ -d "$p" ] && grep -q "NOT MERGED: cannot read the work of 02-c" <<<"$out"'
rm "$lock"

tk 03-d; work 03-d; echo garbage > "$CLOZ_DIR/wt/03-d.env"; rep 03-d-review DONE; fin 03-d-review
ok "malformed worktree record: not merged, says so" '! merged 03-d && [ -d "$p" ] && grep -q "NOT MERGED: cannot read the work of 03-d" <<<"$out"'

tk 04-e; p=$("$S/wt.sh" new f 04-e); echo e > "$p/e.txt"; rep 04-e DONE; "$S/finish.sh" 04-e 2>&1 | true
ok "a reader that closes early does not stop the bookkeeping" '[ -f "$CLOZ_DIR/done/04-e" ] && [ -f "$CLOZ_DIR/panes/04-e-review" ]'
fin 04-e; ok "second run on an unchanged report prints nothing" '[ -z "$out" ]'

printf '#!/bin/sh\nsleep 5 >/dev/null 2>&1 &\n' > "$T/lingers"; chmod +x "$T/lingers"
tk 05-f; p=$("$S/wt.sh" new f 05-f); echo f > "$p/f.txt"; rep 05-f DONE; CLOZ_SPAWN_CMD=$T/lingers fin 05-f
ok "what keeps running does not hold the task lock" 'flock -n "$CLOZ_DIR/locks/05-f" true'
export PI_CODING_AGENT_DIR=$T/pi CLOZ_USAGE_LOG=$T/usage.jsonl; mkdir -p "$T/pi/sessions" "$CLOZ_DIR/meta"
: > "$T/pi/sessions/locked.jsonl"; chmod 000 "$T/pi/sessions/locked.jsonl"
echo '{"id":"06-g","kind":"pi","started":1}' > "$CLOZ_DIR/meta/06-g.json"; tk 06-g; rep 06-g FAIL; fin 06-g
ok "unreadable worker session: the usage row has empty token counts" 'jq -e ".id==\"06-g\" and .tokens.calls==null and .tokens.input==null" "$T/usage.jsonl" >/dev/null'

feature_g; printf '#!/bin/sh\nsleep 30 &\n' > "$T/holds"; chmod +x "$T/holds"
tk 07-h; fixable 07-h; gwork 07-h; rep 07-h-review FAIL; SECONDS=0; CLOZ_SPAWN_CMD=$T/holds fin 07-h-review
ok "a fix spawner whose child holds its output does not keep finish waiting" '[ $SECONDS -lt 15 ] && grep -q "AUTO FIX: launched" <<<"$out"'
exit $fail
