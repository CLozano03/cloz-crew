# AGENTS.md

## Verify before claiming absence
- Before saying something is missing, not implemented or pending, search the code (`scripts/`, `tests/`, `extensions/`) and `git log`, not only the skills or docs. Cite file and line.
- If you have not checked, say "not verified" instead of asserting.
- When proposing improvements, first list what already exists, with paths.

## Human decisions
- Never ask the human in prose: use `ask_user_question` in the same turn (see `skills/cloz-orchestrate/SKILL.md`). Exception: if the human says they cannot see the form, repeat that question as plain text (see "Forms" in that skill).
- Content the human must read to decide goes as plain text in the message before the form; form fields stay short: option label ≤60 chars, header ≤16, description ≤160 (the tool rejects longer ones).

## Workers
- Launch workers only with `cloz-spawn <profile> <skill> <task-id> <ticket>` via `bg_run`. Never raw `herdr` launch verbs, never a foreground `sleep`/poll: `pi/extensions/guard.ts` blocks them (`HERDR_LAUNCH`, `LONG_SLEEP`).

## Memory
- Before non-trivial work, read `memory/INDEX.md` and open only the entries that match the task.
