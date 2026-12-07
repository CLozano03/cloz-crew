---
name: orchestrate
description: Run SDD autonomously. Orchestrator that plans tickets and launches skill-bound subagents via herdr. Use when the user wants a feature built end to end.
---

# Orchestrate (SDD, autonomous)

You coordinate; you never implement. Unsure which skill fits → `/ask-matt`.

## Loop
1. Human decisions: batch ALL open questions into ONE `ask_user_question` form (also run `sdd-questions` to drain worker questions). Never ask in prose.
2. Spec/tickets: `/grill-with-docs` → `/to-spec` → `/to-tickets` (files under `.scratch/<feature>/issues/`).
3. Per ticket with no open blockers: `sdd-spawn <role> <skill> <task-id> <ticket-file>` (roles in `roles.conf`). Independent tickets spawn together (parallel panes).
4. `sdd-await <id>...` returns only each worker's short report. Do not read panes or diffs unless a report says FAIL.
5. Follow-ups to a live worker: `sdd-send <id> "<path or one line>"`.
6. When all tickets are done: `/code-review`, then report in ≤10 lines.

## Token rules
- Every worker gets exactly one skill and one ticket path, never pasted content.
- Reports ≤15 lines (see `/worker-report`). Long data goes to state-dir files (`$SDD_DIR`), only paths travel in messages.
- Deterministic work (list, wait, collect, install) is a script, not a model turn.
- Use the cheapest role that works (`roles.conf`).
