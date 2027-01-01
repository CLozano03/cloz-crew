---
name: cloz-review
description: Review one worker's commit against its ticket. Used by review workers.
---

Review alone; there are no sub-agents. Read the ticket, the diff and the code the diff touches.

1. One verdict per acceptance criterion: `met` or `unmet`, with `path:line` or the command you ran.
2. Look for defects the change causes: wrong behaviour, data loss, security, a broken existing command.
3. Before failing on a defect, check the base commit. Already there and not asked to change: a note, not a FAIL.
4. A bug-fix ticket that names a failing command: run it on the base and on the commit. It must fail before and pass after.

`STATUS: FAIL` only for an unmet criterion or a serious defect the change causes, reproducible with input a user could really give.
Style, naming, code smells and unlikely edge cases are `minor:` notes and never fail a review.
