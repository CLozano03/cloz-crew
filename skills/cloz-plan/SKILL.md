---
name: cloz-plan
description: Turn an idea into a spec and valid tickets before any worker is spawned (grill, spec, tickets, check). Use at the start of cloz-orchestrate, or whenever tickets are missing.
---

# Cloz plan (idea → verified tickets)

Matt's skills `grill-with-docs`, `to-spec`, `to-tickets` are marked `disable-model-invocation`: you cannot invoke them as slash commands and they are not in your skill list. **Read each `SKILL.md` by path and follow it as written.** Do not improvise tickets by hand.

1. Read `~/.agents/skills/grill-with-docs/SKILL.md` and follow it. Every question to the human goes through `ask_user_question` (never prose), following the "Forms" rules of `/cloz-orchestrate`: content to read as message text first, then a short form; if the human cannot see the form, fall back to plain text.
2. Read `~/.agents/skills/to-spec/SKILL.md` and follow it (synthesis, no new interview), including its seam check with the human (via `ask_user_question`). Write it to `.scratch/<feature>/spec.md` using to-spec's template, then print the FULL spec in your message exactly as written, with every template heading (Problem Statement, Solution, User Stories, Implementation Decisions, Testing Decisions, Out of Scope, Further Notes) plus the path. No own summary, no reformatting. In the same turn ask one `ask_user_question`: approve the spec / change something. Spec only, nothing else in that form.
3. Read `~/.agents/skills/to-tickets/SKILL.md` and follow it. Local tracker = files `.scratch/<feature>/issues/NN-<slug>.md`. If the tracker is not configured, ask the human to run `/setup-matt-pocock-skills` (use `ask_user_question`).
3b. to-tickets step 4 IS the approval. Do not write any ticket file yet. Print the FULL breakdown as plain message text (thinking is not visible: a turn with only thinking + the form shows the human nothing), exactly in this shape, one block per ticket, no own summary, no table:

   ```
   1. **<Title>**
      - **Blocked by:** <numbers/titles, or "None (can start immediately)">
      - **What it delivers:** <end-to-end behaviour>
   ```

   Then, in the same turn, one `ask_user_question`: approve the breakdown / adjust granularity / fix blocking edges / merge or split. Iterate (reprint the full list after each change) until approved. Tickets only, no spec, no launch. Only after approval write the files (to-tickets step 5).
4. Run `cloz-ticket-check .scratch/<feature>/issues`. It must exit 0 (every ticket has `Blocked by` and acceptance checkboxes). Fix and re-run until it does; `cloz-spawn` refuses anything else (exit 6). The check also needs `.scratch/<feature>/spec.md` (step 2 writes it); see `docs/GATES.md`.
5. Run `cloz-status` and show its output to the human. Then a separate `ask_user_question`: spawn the tickets it lists as READY (name them) or wait. Spawn only those.

Skipping a step is not allowed even for small tasks: a one-ticket feature still goes through all five.

