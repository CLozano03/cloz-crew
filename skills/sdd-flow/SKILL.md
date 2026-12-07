---
name: sdd-flow
description: Operate the herdr-based autonomous SDD flow (sdd-spawn/await/send/questions). Use when asked to run, delegate, debug or explain it, or before spawning any worker.
---

# SDD flow: operator guide

Roles: **orchestrator** (you, one herdr tab, the only one who talks to the human) and **workers** (one skill + one ticket each, in tab `sdd-workers-<project>`). Full diagrams and formats: [REFERENCE.md](REFERENCE.md). Loop for the orchestrator: `/orchestrate`. Unsure which skill fits: `/ask-matt`.

## Preconditions (stop and say so if any fails)
1. `test "$HERDR_ENV" = 1` (inside herdr) and you are in a git repo.
2. `command -v sdd-spawn jq herdr`; if missing, run `~/cloz-skills/install.sh`.
3. The work is a ticket file (from `/to-tickets`) that a stranger could execute alone.

## Steps
1. **Pick** role (from `~/cloz-skills/roles.conf`; cheapest that fits) and exactly one skill for the ticket. Done when role, skill and ticket path are all named.
2. **Spawn**: `sdd-spawn <role> <skill> <task-id> <ticket-path>`. Independent tickets: spawn all in one command batch. Done when each prints `<id> <pane>`.
3. **Await**: `sdd-await <id>...`. Done when every id printed a report (≤15 lines) or a BLOCKED/gone/timeout line.
4. **Route each report by STATUS**:
   - `DONE` → next ticket whose blockers are all done.
   - `FAIL` → read only the report's NOTES; `sdd-send <id> "<path or one line>"` with the fix hint, then step 3. Read the pane (`herdr agent read <id> --lines 30`) only here.
   - `BLOCKED` → run `sdd-questions`, put **all** pending questions into one `ask_user_question` form, write answers to `$SDD_DIR/answers.md` (path in REFERENCE.md), `sdd-send` the path to the worker.
5. **Close** when no tickets remain: `/code-review`, then report to the human in ≤10 lines.

## Rules
- Never paste ticket or spec content into prompts or messages; send paths.
- Never ask the human in prose; only via the batched form.
- Never write inside the project repo for flow state; it lives in the state dir.
- Workers never talk to the human; they queue questions and report BLOCKED.
