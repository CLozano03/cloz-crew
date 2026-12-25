---
name: cloz-spec
description: Turn the conversation into a spec at .scratch/<feature>/spec.md (no interview, synthesis only). Second step of cloz-plan.
---

1. Explore the repo. Do NOT interview the human.
2. Pick the test seams (reuse existing, highest possible, ideally one) and confirm with `ask_user_question`.
3. Write `.scratch/<feature>/spec.md`. Open with **Original Request**: the human's own messages quoted verbatim (`>`), never paraphrased, plus later ones that changed the scope; redact secrets. Then these headings, in order:
   1. **Problem Statement** and 2. **Solution** (user's view)
   3. **User Stories**: numbered, "As an <actor>, I want <feature>, so that <benefit>"
   4. **Implementation Decisions**: modules, interfaces, schema, API contracts; no file paths or code
   5. **Testing Decisions**: external behaviour, which modules, prior art
   6. **Out of Scope**
   7. **Further Notes**
4. End the turn with the full spec as your final message (no tool call after it); after the human replies, continue at `cloz-plan` step 2.
