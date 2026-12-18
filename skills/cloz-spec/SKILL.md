---
name: cloz-spec
description: Turn the conversation into a spec at .scratch/<feature>/spec.md (no interview, synthesis only). Second step of cloz-plan.
---

Synthesize what you already know; do NOT interview. Explore the repo first; use the glossary vocabulary and respect ADRs. Pick the test seams (reuse existing ones, highest possible, ideally one) and confirm them with the human in a form.
Write `.scratch/<feature>/spec.md` with these headings, in order: **Problem Statement** and **Solution** (user's view); **User Stories** (long numbered list, "As an <actor>, I want <feature>, so that <benefit>"); **Implementation Decisions** (modules, interfaces, schema, API contracts; no file paths or code, except a prototype snippet that encodes a decision); **Testing Decisions** (good test = external behaviour; which modules; prior art); **Out of Scope**; **Further Notes**.
