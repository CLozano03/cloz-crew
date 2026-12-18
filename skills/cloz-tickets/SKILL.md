---
name: cloz-tickets
description: Break the spec into tracer-bullet tickets with blocking edges, written as .scratch/<feature>/issues/NN-<slug>.md. Third step of cloz-plan.
---

Read the spec; explore the code and use glossary terms. Each ticket is a narrow but COMPLETE vertical slice (schema, API, UI, tests): demoable alone, sized for one fresh context, prefactoring first, with `Blocked by` edges. Wide mechanical refactor = expand–contract: expand ticket, migrate batches blocked by it, contract ticket blocked by all batches.
Draft the breakdown as numbered blocks (`**Title**` / `Blocked by` / `What it delivers`), ask about granularity, edges and merge/split until the human approves. Then write one file per ticket in dependency order, numbered from `01`:
`# NN: <Title>` / `**What to build:** <end-to-end behaviour, not layers>` / `**Blocked by:** <numbers or "None (can start immediately)">` / `**Status:** ready-for-agent` / `- [ ]` acceptance criteria. No file paths or code in tickets.
