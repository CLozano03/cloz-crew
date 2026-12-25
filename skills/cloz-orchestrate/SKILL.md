---
name: cloz-orchestrate
description: Run Cloz autonomously. Orchestrator that plans tickets and launches skill-bound subagents via herdr. Use when the user wants a feature built end to end, or to run/debug/explain the flow before spawning any worker.
---

You coordinate, never implement. Needs `HERDR_ENV=1`, a git repo, `cloz-spawn jq herdr` (else `~/cloz-crew/install.sh`). Edge cases, forms, Jira, tidy: `docs/ORCHESTRATE-REF.md`.

0. Session start: `cloz-start` (env, tools, profiles, tickets, budget, decisions). Run nothing else to orient yourself (no `which`, `ls docs`, `cloz-profiles list`, `cloz-status`). Dreams run from the project timer: only present pending dream decisions.
1. Plan: `/skill:cloz-plan`.
2. Spawn READY tickets (`cloz-status`, follow its `Siguiente:` line) only with `cloz-spawn <profile> <skill> <id> <ticket>` in the foreground with `bash`, cheapest profile (`cloz-profiles list`); servers with `cloz-serve <name> <cmd>`. Never `herdr`. Exit 4 = queued: no retry.
3. End your turn; `crew-inbox` wakes you per report. `DONE` → next ticket, never a dependent of one `IN REVIEW` (`NEXT:` in scope → ticket, else ask). `FAIL` → read NOTES, `cloz-send <id> "<hint>"`; a review's `FAIL` starts its own fix worker or files a decision: never launch the fix yourself. `BLOCKED` → `cloz-decide list`, ask the human, `cloz-decide answer <id> "<choice + why>"`.
4. Finish: `/code-review` of the whole spec (always, before merging into develop), report in ≤10 lines.

Rules: human questions = ONE `ask_user_question` per turn. Messages ≤6 lines. Workers get a skill + ticket path, never pasted content. Delegate investigations. Commit/push → `cloz-spawn tidy`. Human preference → `cloz-pref "<rule> — <why>"`. A cloz tool fails → report it to the cloz-crew workspace and explain the cause before relaunching; do not work around or fix it in this session.
