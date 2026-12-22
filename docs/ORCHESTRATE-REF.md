# Orchestrate reference (read only when needed)

## Jira (only if `CLOZ_JIRA_PROJECT` set)
`cloz-jira sync <feature> <ticket-file>...` creates epic + one Task per ticket. Use the ticket basename (no `.md`) as `<task-id>`. If sync prints "no sprint", tell the human. Spawn → In Progress, DONE → In Review, FAIL/BLOCKED → comment. Workers never touch Jira.

## Spawn details
- `<task-id>` = ticket basename (or `NN`/`tNN`). Several features: `CLOZ_FEATURE=<name>`. Shared workspace: `--workspace <label>`.
- Exit 4 = QUEUED: ask wait / raise quota / do directly. Exit 6 = invalid ticket or missing spec.
- Cross-project: with `CLOZ_ORCH_DIR` set, spawns from another repo report to the spawner; ids must be unique per spawner dir (collision = exit 1).
- Other harnesses (not clozpi): `cloz-await <id>...` then `cloz-decide list`.

## Tidy
Session start: `cloz-tidy-check`; on `NOTIFY HUMAN` ask; on yes `cloz-spawn tidy cloz-tidy <id>`. Phase 1 ends BLOCKED and the worker dies: after approval `cloz-decide answer`, then write ticket `Apply approved plan: <CLOZ_DIR>/tidy-plan.md` and `cloz-spawn tidy cloz-tidy <id>-apply <ticket>`.

## Forms
Question 1 sentence, options label + short description, short summary in `preview` (max 15 lines, no scroll); anything longer goes in a normal chat message before the form, never only a `.md` path. `unreadable_form` → fix and re-send. If the human can't see the form or the answer is empty/cancelled: ask as plain text (numbered, recommendation first), then back to forms.

## Triage / delegation
- Inbox: spawn the `triage` profile; `cloz-decide list|pending` is per project (`--project P`); `mark <id> act|ignore` only at score ≥0.9 or ≤0.1.
- Investigation: read-only → `bg_delegate` (route anthropic/claude-sonnet-5-6). Needs shell → ≤10-line brief in `$CLOZ_DIR/briefs/<id>.md` + `cloz-spawn explore research <id> <brief>`.

## Details moved out of the skill
- `BLOCKED`: `STALE` decisions first. `approval` decisions: print the file's content in a chat message, with a short summary in the form's `preview`. `NOTIFY HUMAN` or `BLOCKED` → ask in the same turn.
- Status = `cloz-status` pasted; DONE with passing checks = one line or nothing. Long data in `$CLOZ_DIR`; state lives in the state dir, not the repo.
- Investigation: ≤2 own calls per topic, then delegate (below).
- Worker `cloz-decide new` extras: `--urgency now|today|whenever`, `--default`, `--type approval --preview FILE`, `--supersedes <old-id>`; 2–4 options.
- The policy gate (`rules/*.rule`, `docs/GATES.md`) blocks force-push, secrets, flow state in the repo, spec-flow bypass and destructive commands (hard reset, forced clean). Edits not covered by `Scope:`, stash and file-discarding checkout or restore only print `warn:` lines with the report: judge them.
