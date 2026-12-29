# Orchestrate reference (read only when needed)

## Jira (only if `CLOZ_JIRA_PROJECT` set)
`cloz-jira sync <feature> <ticket-file>...` creates epic + one Task per ticket. Use the ticket basename (no `.md`) as `<task-id>`. If sync prints "no sprint", tell the human. Spawn → In Progress, DONE → In Review, FAIL/BLOCKED → comment. Workers never touch Jira.

## Small path
You never implement, except between `cloz-small start` and `cloz-small done` (inline route). "Do it directly" outside that still needs the guard's confirm. Limits: `docs/GATES.md`, "Small path".

## Spawn details
- `<task-id>` = ticket basename (or `NN`/`tNN`). Several features: `CLOZ_FEATURE=<name>`. Shared workspace: `--workspace <label>`.
- Exit 4 = QUEUED: ask wait / raise quota / do directly. Exit 6 = invalid or unapproved ticket, missing spec, or a blocker that is not DONE.
- Cross-project: with `CLOZ_ORCH_DIR` set, spawns from another repo report to the spawner; ids must be unique per spawner dir (collision = exit 1).
- A handled report closes the pane: after `FAIL`, or an answered `BLOCKED`, put the hint or answer in the ticket and spawn the same id again (worktree reused).
- Other harnesses (not clozpi): `cloz-await <id>...` then `cloz-decide list`.

## Tidy
Session start: `cloz-tidy-check`; on `NOTIFY HUMAN` ask; on yes `cloz-spawn tidy cloz-tidy <id>`. Phase 1 ends BLOCKED and the worker dies: after approval `cloz-decide answer`, then write ticket `Apply approved plan: <CLOZ_DIR>/tidy-plan.md` and `cloz-spawn tidy cloz-tidy <id>-apply <ticket>`.

## Forms
Question 1 sentence, options label + short description, short summary in `preview` (max 15 lines, no scroll); anything longer is the final message of a turn, with the form after the reply (text before a tool call arrives only summarized), never only a `.md` path. `unreadable_form` → fix and re-send. If the human can't see the form or the answer is empty/cancelled: ask as plain text (numbered, recommendation first), then back to forms.

## Triage / delegation
- Inbox: `cloz-decide list|pending`, per project (`--project P`), already sorted by urgency. Checking a worker's work is the automatic review; security review is the `review` profile.
- Investigation: ≤10-line brief in `$CLOZ_DIR/briefs/<id>.md` + `cloz-spawn explore research <id> <brief>` (code, local files) or `cloz-spawn research research <id> <brief>` (web; the brief names the `.md` to write).

## Details moved out of the skill
- `BLOCKED`: `STALE` decisions first. `approval` decisions: end the turn with the file's content as the final message; after the reply, a form with a short summary in `preview`. Other `BLOCKED` or `NOTIFY HUMAN` → ask in the same turn.
- Status = `cloz-status` pasted; DONE with passing checks = one line or nothing. Long data in `$CLOZ_DIR`; state lives in the state dir, not the repo.
- Investigation: ≤2 own calls per topic, then delegate (below).
- Worker `cloz-decide new` extras: `--urgency now|today|whenever`, `--default`, `--type approval --preview FILE`, `--supersedes <old-id>`; 2–4 options.
- The policy gate (`docs/GATES.md`) blocks only a diff that adds a credential. Files outside `Scope:` are a `note:` line: judge it.
