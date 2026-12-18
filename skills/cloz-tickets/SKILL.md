---
name: cloz-tickets
description: Break the spec into tracer-bullet tickets with blocking edges, written as .scratch/<feature>/issues/NN-<slug>.md. Third step of cloz-plan.
---

1. Read the spec and explore the code.
2. Split into tickets: each a narrow but COMPLETE vertical slice (schema, API, UI, tests), demoable alone, sized for one fresh context. Prefactoring first. Wide refactor: expand ticket, migrate batches, contract ticket.
3. PRINT the breakdown as message text before writing any file:
   `1. **Title** / Blocked by: <numbers or None> / What it delivers: <one line>`
4. `ask_user_question`: approve or change. If change, edit and go back to 3.
5. `cloz-phase approve tickets`.
6. Write one file per ticket, from `01`, no file paths or code:
   ```
   # NN: <Title>
   **What to build:** <end-to-end behaviour, not layers>
   **Blocked by:** <numbers or "None (can start immediately)">
   **Status:** ready-for-agent
   - [ ] <acceptance criterion>
   ```
