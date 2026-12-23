# rules/

One `<hazard>.rule` per hazard, read by `scripts/policy-check.sh`. Format (line based):
- `description: <text>`
- `level: warn` (optional): hits are printed as `warn: ...` and do not block. No level, or any other value, blocks.
- `pattern: <ERE>` (one or more; `grep -Ei` syntax, case-insensitive; any match = hit). Evaluated in JavaScript: what would mean something else there (`\d`, `\b`, `\s`, `[[:class:]]`, backslash inside `[ ]`, lazy or `(?` forms) is rejected and blocks
- `use: match|word` (optional): what a removed line must share with an added one to excuse it. `match`: the matched text (`secrets`). `word`: the line before the match, the match and the next word (`skip-spec`). None: the line before the match, the match and the rest of its command.
- `+ <line>` 2-4 positive examples: each must match a pattern
- `- <line>` 2-4 counterexamples: none may match

Patterns run per line over: the report text, the added lines of the worker diff (blocking rules: only uses not already on a removed line of the same file, see `docs/GATES.md`), and one synthetic `FILE: <path>` line per changed file.
`rules/` and `tests/` are not scanned (they hold the examples). `edit-outside-ticket-scope` additionally has a computed check
(changed files vs the ticket's `Scope:` line) in policy-check.sh. `tests/policy.test.sh` validates every example.
