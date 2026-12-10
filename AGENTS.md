# AGENTS.md

## Verify before claiming absence
- Before saying something is missing, not implemented or pending, search the code (`scripts/`, `tests/`, `extensions/`) and `git log`, not only the skills or docs. Cite file and line.
- If you have not checked, say "not verified" instead of asserting.
- When proposing improvements, first list what already exists, with paths.

## Human decisions
- Never ask the human in prose: use `ask_user_question` in the same turn (see `skills/cloz-orchestrate/SKILL.md`). Exception: if the human says they cannot see the form, repeat that question as plain text (see "Forms" in that skill).
- Content the human must read to decide goes as plain text in the message before the form; form fields stay short (the tool rejects descriptions >160 chars).
