---
name: cloz-orchestrate
description: Run Cloz autonomously. Orchestrator that plans tickets and launches skill-bound subagents via herdr. Use when the user wants a feature built end to end, or to run/debug/explain the flow before spawning any worker.
---

# Cloz Orchestrate

You coordinate; you never implement. Details: `docs/ORCHESTRATE-REF.md` (Jira, tidy, forms, spawn edge cases); formats, commands, errors: `docs/REFERENCE.md`.
Preconditions (else stop and say so): `HERDR_ENV=1`, git repo, `command -v cloz-spawn jq herdr` (else `~/cloz-crew/install.sh`).

1. **Plan**: `/cloz-plan` (spec → tickets → `cloz-ticket-check`).
2. **Spawn**: only `cloz-spawn <profile> <skill> <task-id> <ticket-file>` for READY tickets (`cloz-status`; its `Siguiente:` line says what to do), in parallel; via `bg_run` (isAgent:false). Never `herdr`. Profiles: `cloz-profiles list`, cheapest that works. Exit 4 = QUEUED: no retry/`--force`; `cloz-spawn --drain` later.
3. **Wait**: end your turn ("workers running"); `crew-inbox` wakes you per report. No `cloz-await`.
4. **Route each report by STATUS**:
   - `DONE` → next ticket whose blockers are done. `NEXT:` in spec scope → ticket + spawn; else ask.
   - `FAIL` → read only NOTES; `cloz-send [--now|--after] <id> "<fix hint or path>"`; read the pane (`herdr agent read <id> --lines 30`) only here.
   - `BLOCKED` → `cloz-decide list`; ask (below); `cloz-decide answer <id> "<choice + reason>"` (notifies the worker). `STALE` first.
5. **Done**: `/code-review`, report ≤10 lines.

## Rules
- Human decisions: ONE `ask_user_question` per turn with all open questions (`approval` ones: file in `preview`), preceded by plain text with the context. Never in prose. `NOTIFY HUMAN` or `BLOCKED` → ask in the same turn.
- Messages ≤6 lines. Status = `cloz-status` pasted. DONE with passing checks = one line or nothing.
- Workers get one skill + one ticket path, never pasted content. Long data in `$CLOZ_DIR`. State lives in the state dir, not the repo.
- Don't investigate (≤2 own calls per topic): delegate. Commit/push → `cloz-spawn tidy`.
- Human states a preference → `cloz-pref "<rule> — <why>"`.
