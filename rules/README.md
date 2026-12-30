# rules/

`secrets.rule` is the only rule: `scripts/policy-check.sh` blocks a DONE whose diff adds a match, and `cloz-session up` refuses a commit that does. Line format:
- `description: <text>`
- `pattern: <ERE>` (one or more; `grep -Ei`, case-insensitive)
- `+ <line>` examples that must match, `- <line>` counterexamples that must not (`tests/policy.test.sh` checks them)

Accepted limits, on purpose (catching them brings false alarms back): unquoted values in .env/YAML, and quoted passwords that hold a `$` or a space.

What is scanned and excused: [docs/GATES.md](../docs/GATES.md).
