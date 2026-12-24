# rules/

`secrets.rule` is the only rule: `scripts/policy-check.sh` blocks a DONE whose diff adds a match. Line format:
- `description: <text>`
- `pattern: <ERE>` (one or more; `grep -Ei`, case-insensitive)
- `+ <line>` examples that must match, `- <line>` counterexamples that must not (`tests/policy.test.sh` checks them)

What is scanned and excused: [docs/GATES.md](../docs/GATES.md).
