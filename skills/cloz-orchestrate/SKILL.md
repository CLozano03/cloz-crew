---
name: cloz-orchestrate
description: Run Cloz autonomously. Orchestrator that plans tickets and launches skill-bound subagents via herdr. Use when the user wants a feature built end to end.
---

# Cloz Orchestrate (autonomous)

You coordinate; you never implement. Unsure which skill fits → `/ask-matt`.

## Loop
1. Human decisions: batch ALL open questions into ONE `ask_user_question` form (also run `cloz-decide list` to drain worker decisions; answering notifies the worker by itself). Never ask in prose.
   - Any output with `NOTIFY HUMAN` (QUEUED/quota, FAIL, BLOCKED, pending decisions): in the SAME turn call `ask_user_question` with the payload printed under it. Never wait silently, never sleep-loop on quota.
   - `cloz-spawn` exit 4 = QUEUED, not failed: ask (wait / raise quota / do directly); if waiting, do other work and `cloz-spawn --drain` later.
2. Spec/tickets: `/grill-with-docs` → `/to-spec` → `/to-tickets` (files under `.scratch/<feature>/issues/`).
2b. Jira (only if `CLOZ_JIRA_PROJECT` is set): `cloz-jira sync <feature> <ticket-file>...` creates the epic plus one Task per ticket, assigned to the human. Use the ticket file's basename (no `.md`) as `<task-id>` in spawn so statuses follow automatically (spawn → In Progress, DONE → In Review, FAIL/BLOCKED → comment). Workers never touch Jira.
3. Per ticket with no open blockers: `cloz-spawn <profile> <skill> <task-id> <ticket-file>` (profiles: `cloz-profiles list`). Independent tickets spawn together (parallel panes).
4. **In clozpi (non-blocking, default):** after spawning, end your turn with one line ("workers running"). The `crew-inbox` extension pushes each report, death or BLOCKED as a message that wakes you; handle it as below. Keep working on other tickets or answer the human meanwhile; do NOT call `cloz-await`. **Any other harness:** `cloz-await <id>...` blocks and returns only each worker's short report. It returns QUEUED at once for queued workers and appends pending decisions. After EVERY await run `cloz-decide list` (`cloz-decide pending --json` = ready form). Do not read panes or diffs unless a report says FAIL.
5. Follow-ups to a live worker: `cloz-send [--now|--after] <id> "<path or one line>"` (default lands after the running tool; `--after` after the turn; `--now` aborts it, only to stop a wrong path). Human: `/steer`. See docs/STEERING.md.
6. When all tickets are done: `/code-review`, then report in ≤10 lines.

## Token rules
- Every worker gets exactly one skill and one ticket path, never pasted content.
- Reports ≤15 lines (see `/cloz-worker-report`). Long data goes to state-dir files (`$CLOZ_DIR`), only paths travel in messages.
- Deterministic work (list, wait, collect, install) is a script, not a model turn.
- Use the cheapest profile that works (`cloz-profiles list`).
