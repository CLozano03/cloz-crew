#!/usr/bin/env bash
# lib/shared.mts answers what the shell helpers answer (two versions exist until the last caller is TypeScript). Run: tests/shared-ts.test.sh
set -uo pipefail
. "$(dirname "$0")/env.sh"
S=$(cd "$(dirname "$0")/../scripts" && pwd); T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
export HOME=$T LC_ALL=C.UTF-8; fail=0
ok() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
same() { ok "$1" '[ -s "$T/sh" ] && diff "$T/sh" "$T/ts" >&2'; }
ts() { node --input-type=module -e "import * as s from '$S/lib/shared.mts'; const a = process.argv.slice(1); $1" -- "${@:2}"; }

git init -q "$T/a"; git init -q "$T/proj with space"; mkdir "$T/a/sub"
states() { # state dir: own project, cross-project (CLOZ_ORCH_DIR), and one outside an explicit CLOZ_HOME
  local d h o
  for d in "$T/a" "$T/a/sub" "$T/proj with space"; do for h in "" "$T/home"; do for o in "" "$T/home/other-1" "$T/elsewhere-2"; do
    (cd "$d" && export CLOZ_HOME=$h CLOZ_ORCH_DIR=$o && "$@"; echo); done; done; done; }
sh_dir() { (set +e; . "$S/lib.sh"; printf %s "$CLOZ_DIR"; [ -d "$CLOZ_DIR/inbox" ] || printf ' no inbox'); }
states sh_dir > "$T/sh"; rm -rf "$T/home" "$T/elsewhere-2" "$T/.local"
states ts 'process.stdout.write(s.stateDir().dir)' > "$T/ts"; same "state directory"
ok "state directory: inbox created" '[ -d "$T/home/other-1/inbox" ]'

export CLOZ_HOME=$T/home; D=$T/home/state; mkdir -p "$D"/{agents,tickets,briefs,panes}; F=$T/a/.scratch/f/issues; mkdir -p "$F"
ids=(t01 03-login 01-Adapter.Multi_App "with space" "ñandú-É" 9 -x a-very-long-ticket-name-that-goes-over-the-limit-of-32 a-very-long-ticket-name-that-goes-over-the-limit-of-33 recorded)
echo implement-recorded > "$D/agents/recorded"
for i in "${ids[@]}"; do (. "$S/lib/names.sh"; CLOZ_DIR=$D; echo "$(agent_name "$i")"); done > "$T/sh"
ts 'for (const i of a.slice(1)) console.log(s.agentName(i, a[0]))' "$D" "${ids[@]}" > "$T/ts"; same "agent name"

# tickets whose own name ends in -review, against reviews of a ticket
: > "$F/01-peer-review.md"
echo "$F/02-own-review.md" > "$D/tickets/02-own-review"
echo "$D/briefs/03-x-review.md" > "$D/tickets/03-x-review"
: > "$D/briefs/04-queued-review.md"
echo "/gone/issues/05-gone-review.md" > "$D/tickets/05-gone-review"
ids=(plain 01-peer-review 02-own-review 03-x-review 04-queued-review 05-gone-review 06-nothing-review -review x-review-review)
for i in "${ids[@]}"; do (cd "$T/a" && set +e && CLOZ_ORCH_DIR=$D && . "$S/lib.sh" && reviewed "$i"); done > "$T/sh"
ts 'for (const i of a.slice(2)) console.log(s.reviewed(i, a[0], a[1]))' "$D" "$T/a" "${ids[@]}" > "$T/ts"; same "which ticket a review id reviews"

# worker gone: herdr knows only agent "alive"; pane records fresh or old
mkdir "$T/bin"; printf '#!/bin/sh\n[ "$3" = alive ] || [ "$3" = t9-known ]\n' > "$T/bin/herdr"; chmod +x "$T/bin/herdr"
for i in alive 9-known fresh old; do : > "$D/panes/$i"; done; touch -d '-200 sec' "$D/panes/alive" "$D/panes/old" "$D/panes/9-known"
gsh() { for i in alive 9-known fresh old nopane; do (. "$S/lib/agent-state.sh"; CLOZ_DIR=$D; worker_gone "$i" && echo "$i gone" || echo "$i here"); done; }
gts() { ts 'for (const i of a.slice(1)) console.log(i, s.workerGone(i, a[0]) ? "gone" : "here")' "$D" alive 9-known fresh old nopane; }
export PATH=$T/bin:$PATH
for g in "" 1000 0; do CLOZ_DEAD_GRACE=$g gsh; done > "$T/sh"; for g in "" 1000 0; do CLOZ_DEAD_GRACE=$g gts; done > "$T/ts"; same "worker gone"
exit $fail
