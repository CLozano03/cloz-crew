---
name: cloz-plan
description: Turn an idea into a spec and valid tickets before any worker is spawned (grill, spec, tickets, check). Use at the start of cloz-orchestrate, or whenever tickets are missing.
---

# Cloz plan (idea → verified tickets)

Matt's skills `grill-with-docs`, `to-spec`, `to-tickets` are marked `disable-model-invocation`: you cannot invoke them as slash commands and they are not in your skill list. **Read each `SKILL.md` by path and follow it as written.** Do not improvise tickets by hand.

1. Read `~/.agents/skills/grill-with-docs/SKILL.md` and follow it. Every question to the human goes through `ask_user_question` (never prose), following the "Forms" rules of `/cloz-orchestrate`: content to read as message text first, then a short form; if the human cannot see the form, fall back to plain text.
2. Read `~/.agents/skills/to-spec/SKILL.md` and follow it (synthesis, no new interview). Before asking the human to approve the spec, PRINT it in your message as plain text: goal, what will be built, what is out of scope, key decisions, risks (the full spec, or a summary of ≤15 lines plus its path). Only then the short approval form.
3. Read `~/.agents/skills/to-tickets/SKILL.md` and follow it. Local tracker = files `.scratch/<feature>/issues/NN-<slug>.md`. If the tracker is not configured, ask the human to run `/setup-matt-pocock-skills` (use `ask_user_question`).
3b. Follow to-tickets step 4 as Matt wrote it: PRINT the breakdown as a numbered list in your message (for each ticket: **Title**, **Blocked by**, **What it delivers**), then ask only the short questions (granularity, blocking edges, merge/split). Nothing more.
4. Run `cloz-ticket-check .scratch/<feature>/issues`. It must exit 0 (every ticket has `Blocked by` and acceptance checkboxes). Fix and re-run until it does; `cloz-spawn` refuses anything else (exit 6). The check also needs `.scratch/<feature>/spec.md` (step 2 writes it); see `docs/GATES.md`.
5. Run `cloz-status` and show its output to the human. Spawn only tickets it lists as READY.

Skipping a step is not allowed even for small tasks: a one-ticket feature still goes through all five.

## Hard rule: never approve blind
The human does NOT see tool calls (bash/write heredocs, command output): print the spec summary and the ticket list as plain message text, not inside a tool call.
An approval form (`ask_user_question`) for a spec, breakdown, plan or any "launch X?" decision MUST be preceded in the same message by plain text saying what will be done and what approving triggers (workers spawned, files touched, cost). If you are about to call the form and the text above it does not contain that, stop and write it first. A form that only says "approve?" is a bug.
