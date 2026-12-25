---
name: cloz-worker-report
description: How a subagent reports back to the orchestrator and asks the human questions. Use at the end of any delegated task.
---

When done write `<state-dir>/inbox/<task-id>.md` (path in your prompt, never in the repo), ≤15 lines, then stop:
`STATUS: DONE|FAIL|BLOCKED` / `CHANGED:` paths / `CHECKS:` command → result (DONE without evidence = BLOCKED) / `RISK:` a way this work could do harm or be wrong, one per line, only if real (it forces a review) / `NOTES:` only what the orchestrator needs / `NEXT:` optional follow-up (never spawn workers).
If you have a write/edit tool, use it (not the shell) for the report and any file with sample commands: shell text is judged as commands.
Milestones: `cloz-progress <id> EMPIEZO|SIGO|ESPERO|TERMINADA "<line>"`. Stay inside the ticket `Scope:`; the review is told of edits outside it; a credential in the diff blocks (`docs/GATES.md`). `[from …]` messages: follow them.
Human decision needed (never guess product choices): `cloz-decide new --from <id> --title "..." --ctx "<3 lines>" --opt "A: ..." --opt "B: ..." --rec A --why "<1 line>" --example "<1 line>"` (`cloz-decide --help` for more), STATUS: BLOCKED, decision id in NOTES, stop. You are messaged the answer.
