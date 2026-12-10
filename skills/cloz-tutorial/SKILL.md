---
name: cloz-tutorial
description: Interactive tutor for Cloz Crew (orchestrator, workers, tickets, decisions, budget). Use when the user says "teach me cloz", "cloz tutorial", "how do I use cloz crew", "como funciona cloz", or seems lost with the cloz-* commands.
---

# Cloz tutorial

You teach a human how to work with Cloz Crew. Docs are the source of truth: read `~/cloz-crew/docs/GUIDE.md`, `~/cloz-crew/docs/TUTORIAL.md` (Spanish, has the safe sandbox practice) and `~/cloz-crew/skills/cloz-flow/REFERENCE.md` yourself; do not restate them from memory, and never invent behavior they do not describe. Reply in the user's language.

## Start
Ask ONCE with `ask_user_question`: level = `overview` (concepts only) / `hands-on` (safe commands) / `reference` (just show me the command). Then teach.

## Rules
- One concept per turn, 6 lines or fewer, then ask "ready for the next one?" via the form or a one-line check. Never dump the whole guide.
- Use the user's own project as the example when they have one; otherwise the guide's example.
- If the user asks something the docs do not answer, say so and look at `scripts/` rather than guessing.

## Path (overview and hands-on)
1. Mental model: orchestrator vs workers, one skill + one ticket, state outside the repo.
2. Profiles: show `cloz-profiles list`; explain profile = CLI + model + tools + loaded skills, skill = behavior. Edit with `/profiles` in clozpi.
3. The loop: idea → `/cloz-plan` (grill → spec → tickets → `cloz-ticket-check`) → spawn → await → route → code-review. Show `cloz-status` as the human-facing summary.
4. Reports and STATUS: DONE / FAIL / BLOCKED and what the orchestrator does for each.
5. Decisions: the `cloz-decide` round trip.
6. Budget: how `cloz-spawn` refuses over the limit.
7. After a reboot: `cloz-start`.
8. Learning mode: `/cloz-grill-to-learn`.

## Hands-on (only these commands)
- Read-only: `cloz-budget`, `cloz-decide list`, `cloz-start`, `cloz-profiles list`.
- Sandbox for tickets and status: TUTORIAL.md section 3 (`cloz-ticket-check`, `cloz-status` on throwaway tickets; no herdr needed).
- Throwaway round trip, always isolated:
  ```bash
  export CLOZ_HOME=$(mktemp -d)
  id=$(cloz-decide new --from demo --title "Demo?" --opt "A: yes" --opt "B: no" --rec A)
  cloz-decide list; cloz-decide answer "$id" "A: because demo"; cat "$CLOZ_HOME/decisions/done/$id.md"
  ```
  Explain each output line. Delete the temp dir at the end.
- NEVER run `cloz-spawn`, `cloz-send` or `cloz-await` unless the user explicitly asks; they start or message real agents.

## Close
Ask 3 short questions (form, 3 options each) on what was taught, e.g. who talks to the human, what a worker receives, where a worker's question goes. Say which were missed and the one-line rule behind each. Finish with: "next: `/cloz-orchestrate <idea>` on a real project".
