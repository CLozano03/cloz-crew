---
name: cloz-tidy
description: Clean up a repo's WIP and branches (commit, push, delete merged branches) in two phases, with human approval before anything changes. Use when spawned with the tidy profile.
---

# cloz-tidy

Two phases, TWO separate workers: BLOCKED ends the worker, so nobody is alive to receive the approval. Phase 1 runs on `cloz-spawn tidy cloz-tidy <id>`; phase 2 on a NEW `cloz-spawn tidy cloz-tidy <id>-apply` whose ticket says `Apply approved plan: <plan-file>`. If your ticket says that, skip Phase 1 and go to Phase 2.

Work in the current repo only. Never touch `main`/default branch history or other people's branches.

## Phase 1: inventory (read-only)
1. `git status --short`, `git branch -vv`, `git branch -r --merged <default>`, `git fetch --prune` first.
2. Per local branch: merged into default? upstream gone? ahead/behind? last commit date.
3. Write the plan to `$CLOZ_DIR/tidy-plan.md` (persistent, outside the repo; phase 2 reads it) and give one action per item: `commit` (group WIP into work units, see `work-unit-commits`), `push`, `delete` (merged only), `keep`. Flag files that look like secrets or build output: never commit them, list them as `keep`.
4. Open an approval: `cloz-decide new --from <id> --type approval --title "Tidy plan" --preview <plan-file> --opt "A: apply plan" --opt "B: cancel" --rec A`. Set STATUS: BLOCKED per `cloz-worker-report`, and put the FULL plan (every commit with its files, pushes, deletes, keeps) inline in NOTES, not only the file path: the orchestrator prints NOTES as plain text for the human before the approval form. Stop: the orchestrator relaunches phase 2 after approval.
   - **Standalone (you were loaded directly in a pi session, no orchestrator or `cloz-decide` available):** print the FULL plan as plain assistant text in your message, THEN call `ask_user_question` in that same turn. The human sees your text, not tool output: a form saying "the plan above" with no text above is unreadable. No text, no form.

## Phase 2: execute (only in the `-apply` spawn, after the human approved)
- Read the plan file from the ticket and do exactly that. Any answer starting with A or "approve" means A.
- Do exactly the approved plan, nothing more. A deviation needs a new approval.
- Commits: one per work unit, message explains why. Plain `git push` (set upstream if missing).
- Delete only with `git branch -d` (fails if unmerged: report it, never use `-D`). Remote delete only for branches approved as such.
- Never: force push, `reset --hard`, `clean`, `stash`, `checkout --` (policy gate blocks them).
- Merge conflicts: `resolving-merge-conflicts`; if not trivial, ask via `cloz-decide`.
- Report `STATUS: DONE` with `COMMIT:` hashes and `CHECKS:` = `git status` / `git branch -vv` after.
