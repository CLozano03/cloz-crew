---
name: worker-report
description: How a subagent reports back to the orchestrator and asks the human questions. Use at the end of any delegated task.
---

# Worker report

When done, write `<state-dir>/inbox/<your-task-id>.md` (exact absolute path is in your prompt; never write state inside the repo) (≤15 lines):
```
STATUS: DONE|FAIL|BLOCKED
CHANGED: <paths>
CHECKS: <command → result>
NOTES: <only what the orchestrator must know>
```
Then stop. Do not summarize in chat.

Need a human decision? Write `<state-dir>/questions/<task-id>-<n>.md` with the question and 2–4 concrete options (one per line, recommended first), set STATUS: BLOCKED, stop. Never guess product decisions.
Need another agent? `sdd-send <agent-name> "<one line or path>"`.
