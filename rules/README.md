# rules/

One `<hazard>.rule` per hazard, read by `scripts/policy-check.sh`. Format (line based):
- `description: <text>`
- `level: warn` (optional): hits are printed as `warn: ...` and do not block. No level, or any other value, blocks.
- `pattern: <ERE>` (one or more; case-insensitive `grep -Ei`; any match = hit)
- `+ <line>` 2-4 positive examples: each must match a pattern
- `- <line>` 2-4 counterexamples: none may match

Patterns run per line over: the report text, the added lines of the worker diff, and one synthetic `FILE: <path>` line per changed file.
`rules/` and `tests/` are not scanned (they hold the examples). `edit-outside-ticket-scope` additionally has a computed check
(changed files vs the ticket's `Scope:` line) in policy-check.sh. `tests/policy.test.sh` validates every example.
