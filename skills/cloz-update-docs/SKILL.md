---
name: cloz-update-docs
description: Bring the living docs in line with a finished feature, fixing only what its diff made false or left out. Use after the whole-spec review, before merging into develop, when the feature changes something people use.
---

Documentation only: never change code, tests or skills. A mismatch that looks like a code bug goes in NOTES.

1. Read the spec and the whole diff of the feature against its base (`git diff <base>...HEAD`; base = `develop` unless the ticket names another).
2. List what changed for whoever uses it: commands, options, defaults, file formats, steps, limits. Include what was removed or renamed.
3. Search the living docs for each item, by its name and by what it does: a stale sentence often does not name the command. Reread in full, sentence by sentence, every section that explains something that changed. Living = README and docs that describe today. Skip history: decisions, research, incidents, changelogs.
4. Before editing, check the sentence against the code, not against the spec or a commit message.
5. Fix only sentences the feature made false, and add what a user needs where that topic already lives. Keep the document's language and style. No new files, no rewording of text that is still true.
6. Run only the repo's docs test, if it has one, then commit.

Report each change as `doc:line`, before → after, and the `path:line` that proves it. List what you could not verify. Nothing to change is a valid result: say which docs you searched.
