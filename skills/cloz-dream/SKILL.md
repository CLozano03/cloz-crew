---
name: cloz-dream
description: Out-of-band memory consolidation. Read a digest of recurring agent failures and propose a diff to AGENTS.md/skills/rules. Use when spawned by dream.sh.
---

Read the digest named in your prompt. Pick only patterns that repeat (≥2 occurrences or ≥2 sessions) and that a standing instruction would prevent.
For each: open the evidence session/report, confirm the cause, then write the smallest edit to `AGENTS.md`, a skill or a rule. Prune lines the evidence shows are stale or wrong.
Output ONE unified diff (`git diff` format) to the path in your prompt. Put the evidence (pattern, count, session file) in the commit-style comment of each hunk's file header or in NOTES.
Never apply the patch, never edit repo files directly, never touch `~/.agents/skills` outside the repo. Nothing repeats → no patch, STATUS: DONE, say so in NOTES.
Report per `cloz-worker-report`.
