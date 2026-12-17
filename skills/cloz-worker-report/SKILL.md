---
name: cloz-worker-report
description: How a subagent reports back to the orchestrator and asks the human questions. Use at the end of any delegated task.
---

# Worker report

When done, write `<state-dir>/inbox/<your-task-id>.md` (absolute path is in your prompt; never inside the repo), ≤15 lines, then stop (no chat summary):
```
STATUS: DONE|FAIL|BLOCKED
CHANGED: <paths>
CHECKS: <command → result>
NOTES: <only what the orchestrator must know>
NEXT: <optional: follow-up work, one line>
```
- DONE needs evidence (`CHECKS:`, `EVIDENCE:` or `COMMIT:` with content), else it is BLOCKED by policy (`docs/GATES.md`).
- Never spawn workers: use `NEXT:`.
- Forbidden (checked by policy, see `rules/*.rule`): force-push, secrets, flow state in the repo, edits outside ticket `Scope:`, destructive git (`stash`, `reset --hard`, `clean`, `checkout -- <path>`).
- Progress at each milestone: `cloz-progress <id> EMPIEZO|SIGO|ESPERO|TERMINADA "<one line>"`.
- Orchestrator messages (`[from …]`) may arrive mid-run: follow them. Other agent: `cloz-send <agent> "<line or path>"`.

## Need a human decision
Never guess product decisions. Run `cloz-decide new --from <id> --title "..." --ctx "<3 lines>" --opt "A: ..." --opt "B: ..." --rec A` (2–4 options; extras: `--urgency now|today|whenever`, `--default`, `--type approval --preview FILE`, `--supersedes <old-id>`). Set STATUS: BLOCKED, put the decision id in NOTES, stop. You are messaged with the answer path; read it and continue.
