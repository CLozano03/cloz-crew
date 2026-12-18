---
name: cloz-handoff
description: Compact the current conversation into a handoff document for a fresh agent session. Human-invoked; the argument says what the next session is for.
---

Write a handoff doc so a fresh agent can continue. Save it in the OS temp dir, not the workspace. Include a "suggested skills" section naming the skills the next agent should load. Reference existing artifacts (specs, plans, ADRs, issues, commits, diffs) by path or URL instead of repeating them. Redact secrets and personal data. If the user gave an argument, tailor the doc to that next task.
