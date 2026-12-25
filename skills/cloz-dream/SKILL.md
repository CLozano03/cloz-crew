---
name: cloz-dream
description: Out-of-band memory consolidation. Read a digest of recurring agent failures and propose a diff to AGENTS.md/skills/rules. Use when spawned by dream.sh.
---

Read the digest and `memory/INDEX.md` named in your prompt. The digest also lists human corrections: a correction repeated across sessions is a preference worth recording. Pick only patterns that repeat (≥2 occurrences or ≥2 sessions) and that a standing instruction would prevent.
For each: open the evidence session/report, confirm the cause, then write the smallest edit: a standing rule goes to `AGENTS.md`, a skill or a rule; a fact or preference goes to `memory/<topic>.md` (with the source session file) plus one line in `memory/INDEX.md`. The repo is public: memory and diffs hold a paraphrase plus the session file name, never literal human quotes, paths outside the repo or personal data. A memory repeating in ≥3 sessions becomes a standing rule instead. Prune lines the evidence shows are stale or wrong. `AGENTS.md` stays ≤40 lines: if it would pass that, the diff also removes or merges the weakest rules.
Output ONE unified diff (`git diff` format) to the path in your prompt. Put the evidence (pattern, count, session file) in the commit-style comment of each hunk's file header or in NOTES.
Never apply the patch, never edit repo files directly, never touch `~/.agents/skills` outside the repo. Nothing repeats → no patch, STATUS: DONE, say so in NOTES.
Report the way your prompt says; a timer run writes no inbox report.
