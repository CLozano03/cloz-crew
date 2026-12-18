---
name: cloz-tidy
description: Clean up a repo's WIP and branches (commit, push, delete merged branches) in two phases, with human approval before anything changes. Use when spawned with the tidy profile.
---

Two workers (BLOCKED ends a worker): phase 1 = `cloz-spawn tidy cloz-tidy <id>`; phase 2 = a NEW spawn `<id>-apply` whose ticket says `Apply approved plan: <plan-file>` (then skip phase 1). Current repo only; never touch the default branch history or others' branches.

**Phase 1 (read-only):** `git fetch --prune`, `git status --short`, `git branch -vv`, per branch: merged? upstream gone? ahead/behind? Write `$CLOZ_DIR/tidy-plan.md`, one action per item: `commit` (WIP grouped by work unit, `work-unit-commits`), `push`, `delete` (merged only), `keep` (also anything secret-like or build output). Then `cloz-decide new --from <id> --type approval --title "Tidy plan" --preview <plan> --opt "A: apply" --opt "B: cancel" --rec A`, STATUS: BLOCKED, the FULL plan inline in NOTES. Standalone (no orchestrator): print the plan as text, then `ask_user_question`.

**Phase 2 (after approval, A or "approve"):** do exactly the plan, nothing more (a deviation needs a new approval). One commit per work unit, message says why; plain `git push`; `git branch -d` only (never `-D`); conflicts → `resolving-merge-conflicts`, else `cloz-decide`. Report DONE with `COMMIT:` hashes and `CHECKS:` = `git status`, `git branch -vv`.
