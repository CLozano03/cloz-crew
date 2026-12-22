---
name: cloz-implement
description: Implement a piece of work from a spec or ticket (tdd at agreed seams, code-review at the end, commit). Used by implement/migrate workers.
---

Implement the work in the ticket (or the spec the human names). Use `tdd` where possible, at pre-agreed seams.
Run typechecking regularly, single test files regularly, the full suite once at the end (use the repo's own runner if it has one).
When done, use `code-review` on the work, then commit to the current branch.
