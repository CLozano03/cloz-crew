# AGENTS.md

- Before saying something is missing or pending, search `scripts/`, `tests/`, `pi/extensions/` and `git log`. Cite file and line, or say "not verified".
- Before proposing improvements, list what already exists, with paths.
- Ask the human with `ask_user_question`, never in prose. If they cannot see the form, repeat it as plain text.
- Long explanations are the final message of a turn; open the form after the reply (text before a tool call arrives only summarized). Never give only a `.md` path: the human does not read raw markdown.
- Before proposing a change to the flow, read `docs/research/sota/README.md` and the matching topic. Include one bold option that replaces or deletes a core piece, with a cheap test. Guards against only small, safe tweaks.
- Before non-trivial work, read `INDEX.md` in the dir `cloz-dream memory` prints and open only the matching entries.
- Enforce limits in code (script, test, guard), not in prose. Keep unavoidable prose rules short and say what they guard against.
- Runs over about a minute: before starting, say in one line what runs and its ETA; if it would print nothing until the end, add progress output first. Guards against silent waits, where the human has to ask what is happening or why it is slow.
- Run the shell tests with `tests/run.sh`, once, at the end; never loop over `tests/*.test.sh`. While working, run only the tests of the command you change.
- Outside a `cloz-session` copy: when a change is finished and checked, commit only its files; never push. Guards against work piling up uncommitted.
