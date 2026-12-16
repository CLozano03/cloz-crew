---
name: cloz-worker-report
description: How a subagent reports back to the orchestrator and asks the human questions. Use at the end of any delegated task.
---

# Worker report

When done, write `<state-dir>/inbox/<your-task-id>.md` (exact absolute path is in your prompt; never write state inside the repo) (≤15 lines):
```
STATUS: DONE|FAIL|BLOCKED
CHANGED: <paths>
CHECKS: <command → result>
NOTES: <only what the orchestrator must know>
NEXT: <optional: follow-up work you found that needs another worker, one line>
```
Never spawn workers yourself: put follow-up work in `NEXT:`; the orchestrator decides.
`STATUS: DONE` needs an evidence line (`CHECKS:`, `EVIDENCE:` or `COMMIT:` with content), or `cloz-finish` treats the report as BLOCKED by policy; a `STATUS:` line is mandatory. Policy rules (`rules/`, `docs/GATES.md`) also scan your diff: no force-push, secrets, flow state in the repo or edits outside the ticket's `Scope:`.
Never `git stash`, `git reset --hard`, `git clean` or `git checkout -- <path>`; `git restore` only inside the ticket Scope (policy gate, exit 7).
Then stop. Do not summarize in chat.

Need a human decision? Run `cloz-decide new --from <your-task-id> --title "..." --ctx "<3 lines>" --opt "A: ..." --opt "B: ..." --rec A [--urgency now|today|whenever] [--default "<what happens if ignored>"] [--type decision|approval] [--preview FILE] [--supersedes <old-id>]` (2–4 options, recommended via `--rec`; `approval` = yes/no on an artifact, give the exact text in `--preview FILE`; `--supersedes` when your question replaces an earlier one), set STATUS: BLOCKED, put the printed decision id in NOTES, stop. Never guess product decisions. You are messaged automatically with the path of the answer (`~/.local/state/cloz/decisions/done/<id>.md`); read it and continue.
Need another agent? `cloz-send [--now|--after] <agent-name> "<one line or path>"`. Messages from the orchestrator may arrive mid-run (`[from …]`, `[interrupted by orchestrator]`): follow them.
