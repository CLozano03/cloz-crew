#!/usr/bin/env bash
# decide.sh new|list|show|answer|sweep -> ONE global decision inbox for every agent/project (the human reads only this).
#   new --from A --title T [--type decision|approval|info] [--urgency now|today|whenever] [--project P] [--ctx TEXT]
#       [--why TEXT] [--example TEXT] --opt "A: ..." --opt "B: ..." [--rec A] [--default TEXT] [--worker NAME] [--expires HOURS] [--supersedes ID] [--preview FILE]
#       type decision = pick an option (>=2 --opt); approval = yes/no on an artifact (--preview FILE = exact text/diff to show);
#       info = FYI the human acks (no options). --expires defaults to now:none, today:24h, whenever:72h.
#   list [--all] [--no-sweep] [--project P]   open decisions, most urgent first; runs `sweep` first
#   pending [--json] [--project P]  open decisions as an ask_user_question payload (what cloz-await prints)
#   (list/pending show only decisions of --project P, default = current repo's name; unscoped ones always; P=all shows everything)
#   show <id>                   whole file
#   answer <id> TEXT            records the answer, moves it to done/, and messages the asking worker (cloz-send) if it is alive
#   score <id>                  asks jevos "does this need a human?" (also run by `new`, best effort). >=0.9 mark `escalation: act`,
#                               <=0.1 mark `escalation: ignore`, between or jevos down -> untouched (human form). Never closes/approves.
#                               Every input, score, outcome -> $CLOZ_HOME/decisions/log.jsonl. CLOZ_JEVOS_CMD overrides jevos.sh (tests).
#   sweep                       past expiry: urgency whenever + a default -> answered with the default; anything else -> marked STALE.
#                               Also marks STALE (+ stale_reason) when its worker's pane record is left but the agent is gone, or the worker
#                               reported DONE after asking. A STALE one created 3+ days ago is archived (done/, status: unanswered; not one expired
#                               with a default). Never answers or decides by itself.
#   --why/--example: one short line each, shown before the question by `pending --json` (batches of <=4; stale ones grouped in one question).
# The logic is lib/decide.mts, run by Node directly (no build step).
exec node "$(dirname "$(readlink -f "$0")")/lib/run-ts.mjs" decide.mts "$@"
