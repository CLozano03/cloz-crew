---
name: cloz-plan
description: Turn an idea into a spec and valid tickets before any worker is spawned (grill, spec, tickets, check). Use at the start of cloz-orchestrate, or whenever tickets are missing.
---

# Cloz plan

Matt's skills are not invocable: read each `SKILL.md` by path and follow it. Never write tickets by hand. Every question to the human goes through `ask_user_question`, with the context as message text first. No step is skippable, even for one ticket.

1. **Grill**: read `~/.agents/skills/grill-with-docs/SKILL.md`.
2. **Spec**: read `~/.agents/skills/to-spec/SKILL.md`; write `.scratch/<feature>/spec.md`. Print the FULL spec in your message (all template headings, no own summary), then ask: approve / change.
3. **Tickets**: read `~/.agents/skills/to-tickets/SKILL.md`. Local tracker: `.scratch/<feature>/issues/NN-<slug>.md`. Before writing any file, print the FULL breakdown as message text, one block per ticket:
   ```
   1. **<Title>**
      - **Blocked by:** <numbers/titles or "None">
      - **What it delivers:** <end-to-end behaviour>
   ```
   Then ask: approve / adjust / merge or split. Iterate until approved, then write the files.
4. **Check**: `cloz-ticket-check .scratch/<feature>/issues` must exit 0 (`docs/GATES.md`). Fix and re-run.
5. **Launch**: show `cloz-status`, ask: spawn the READY tickets (name them) or wait.
