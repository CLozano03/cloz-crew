---
name: cloz-grill-to-learn
description: Grill the user on a design so that THEY learn, not just decide. Wraps grill-with-docs but makes the user answer before seeing the recommendation. Use when the user says "grill me to learn", "enséñame mientras diseñamos", or wants to stop accepting recommendations blindly.
---

Invoke the "grilling" and "domain-modeling" skills (the two `grill-with-docs` is made of; it cannot be invoked by the model itself). Design tree, ADRs and glossary go in the project repo, as usual. Then override ONLY the round format of `grilling` below.

## Round protocol (replaces the `→ recommended` line)

1. Ask the frontier as ONE `ask_user_question` form. Per question: the options, **no recommendation shown**, plus a 2-3 line **concept note** (what it is, the trade-off, what breaks if chosen wrong). Add a confidence choice: `guess / fairly sure / sure`.
2. After the answers, reveal for each question: your recommendation and why.
   - Match → one line, move on.
   - Mismatch → explain the gap in ≤5 lines, ask "keep yours or switch?" (their call; both are valid if reasoned).
   - `sure` but wrong, or `guess` and right → flag it as a **learning record** candidate.
3. If the user says "accept recommended" without a reason, ask for ONE line why. No reason → mark the decision `not understood`, and revisit it at the end.
4. Dense concept? Offer a short HTML mini-lesson (as `/teach` does) instead of a long explanation.

## Close: quiz, then record

- Quiz: 2-3 decisions from the session (prefer `not understood` and flagged ones). Ask them again WITHOUT showing prior answers; same-length options, no formatting clues.
- Record what they missed or doubted in `~/learning/records/NNNN-<dash-case>.md` (personal, global; never in the project repo): decision, their answer + confidence, the correct reasoning, one-line rule of thumb. Next session, start by reviewing 1-2 old records (retrieval practice).

## Rules
- Facts: look them up yourself (sub-agent); never ask the user what you can find.
- Never reveal a recommendation before the user's answer, even if asked to skip: offer "answer fast with `guess`" instead.
- ADRs/glossary → repo (team). Learning records → `~/learning/` (only the user).
