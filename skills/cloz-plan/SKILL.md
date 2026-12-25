---
name: cloz-plan
description: Turn an idea into a spec and valid tickets before any worker is spawned (grill, spec, tickets, check). Use at the start of cloz-orchestrate, or whenever tickets are missing.
---

Small tasks do not come here: see the route step of `cloz-orchestrate`.

Read each step's `SKILL.md` by path (`~/.agents/skills/<name>/SKILL.md`; callable ones may be loaded with the Skill tool). Never write tickets by hand. Each step ends the turn with its artifact in full as the final message (text written before a tool call reaches the human only as a summary); after their reply, `ask_user_question` (approve / change), then `cloz-phase approve <step>` (refused unless a form was answered; the guard blocks `issues/` writes before `tickets`).

1. `cloz-grill-to-learn` (runs `grilling` + `domain-modeling`; the human reasons through 1-2 key decisions): until the human confirms shared understanding.
2. `cloz-spec` → `.scratch/<feature>/spec.md`; show it, approve, `cloz-phase approve spec`.
3. `cloz-tickets`: show the numbered breakdown (`**Title**` / `Blocked by` / `What it delivers`); iterate; `cloz-phase approve tickets`; then write the files. Add `**Review:** no (reason)` to a ticket unless others build on it or it merges, deletes, or touches permissions or data.
4. `cloz-ticket-check .scratch/<feature>/issues` must exit 0 (`docs/GATES.md`); then `cloz-jira sync <feature> .scratch/<feature>/issues/*.md` (no-op without Jira; if it prints "no sprint", tell the human); `cloz-status`: ask which READY tickets to spawn.
