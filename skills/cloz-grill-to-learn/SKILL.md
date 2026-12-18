---
name: cloz-grill-to-learn
description: Grill the user on a design so that THEY learn, not just decide. Wraps grill-with-docs but makes the user answer before seeing the recommendation. Use when the user says "grill me to learn", "enséñame mientras diseñamos", or wants to stop accepting recommendations blindly.
---

Run the `grilling` and `domain-modeling` skills (what `grill-with-docs` is made of; ADRs and glossary go in the repo), overriding only the round format:

1. One `ask_user_question` per frontier: options with NO recommendation, a 2-3 line concept note each (what it is, trade-off, what breaks if wrong), plus confidence `guess / fairly sure / sure`. Never reveal a recommendation first, even if asked: offer "answer fast with `guess`".
2. After answers, give your recommendation: match → one line; mismatch → ≤5 lines on the gap, "keep yours or switch?". `sure` but wrong, or `guess` and right → learning-record candidate. "Accept recommended" with no reason → ask ONE line why, else mark `not understood`.
3. Close: re-ask 2-3 decisions (prefer `not understood`) without prior answers; write what they missed to `~/learning/records/NNNN-<dash-case>.md` (decision, answer + confidence, correct reasoning, rule of thumb; never in the repo). Next session, review 1-2 old records.
Look facts up yourself (sub-agent); never ask what you can find.
