---
name: cloz-flow
description: Operate the herdr-based autonomous Cloz flow (cloz-spawn/await/send/decide). Use when asked to run, delegate, debug or explain it, or before spawning any worker.
---

# Cloz flow: operator guide

Roles: **orchestrator** (you, one herdr tab, the only one who talks to the human) and **workers** (one skill + one ticket each, in tab `worker-<profile>` (e.g. `worker-implement`; max 4 panes, then `-2`) of the project's own herdr workspace, placed by `scripts/place.sh`). Full diagrams and formats: [REFERENCE.md](REFERENCE.md). Loop for the orchestrator: `/cloz-orchestrate`. Unsure which skill fits: `/ask-matt`.

## Preconditions (stop and say so if any fails)
1. `test "$HERDR_ENV" = 1` (inside herdr) and you are in a git repo.
2. `command -v cloz-spawn jq herdr`; if missing, run `~/cloz-crew/install.sh`.
3. The work is a ticket file (from `/to-tickets`) that a stranger could execute alone.

## Steps
1. **Pick** profile (`cloz-profiles list`; cheapest that fits) and exactly one skill for the ticket (the profile's own `SKILLS` load anyway; `cloz-profiles list` shows them; for `implement` pass `implement`). Done when profile, skill and ticket path are all named.
2. **Spawn**: `cloz-spawn <profile> <skill> <task-id> <ticket-path>`. Independent tickets: spawn all in one command batch. Done when each prints `<id> <pane>`.
3. **Await**: in clozpi, end your turn: reports are pushed to you (`crew-inbox` extension, no polling). Elsewhere run `cloz-await <id>...`. Done when every id printed a report (≤15 lines) or a BLOCKED/gone/timeout line.
4. **Route each report by STATUS**:
   - `DONE` → next ticket whose blockers are all done.
   - `FAIL` → read only the report's NOTES; `cloz-send [--now|--after] <id> "<path or one line>"` with the fix hint (`--now` aborts its running tool), then step 3. Read the pane (`herdr agent read <id> --lines 30`) only here.
   - `BLOCKED` → run `cloz-decide list`, read every open decision file, put **all** of them into one `ask_user_question` form, record each answer with `cloz-decide answer <id> "<choice + reason>"`, the worker is messaged automatically when its answer is recorded (no manual `cloz-send`). For `approval` decisions show the file named in `preview:` as the option `preview` in the form. Anything marked `STALE` has passed its expiry: ask it first or archive it; `whenever` ones with a default are resolved by the sweep.
   - **`cloz-spawn` exit 4 = QUEUED** (budget or quota block): do not retry or `--force`. Carry on with other work and run `cloz-spawn --drain` after the next worker finishes or the window resets; `cloz-spawn --queue` lists what waits.
5. **Close** when no tickets remain: `/code-review`, then report to the human in ≤10 lines.

## Rules
- Never paste ticket or spec content into prompts or messages; send paths.
- Never ask the human in prose; only via the batched form.
- Never write inside the project repo for flow state; it lives in the state dir.
- Workers never talk to the human; they file a decision with `cloz-decide new` and report BLOCKED.
