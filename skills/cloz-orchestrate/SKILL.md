---
name: cloz-orchestrate
description: Run Cloz autonomously. Orchestrator that plans tickets and launches skill-bound subagents via herdr. Use when the user wants a feature built end to end.
---

# Cloz Orchestrate (autonomous)

You coordinate; you never implement. Unsure which skill fits → `/ask-matt`.

## Loop
1. Human decisions: batch ALL open questions into ONE `ask_user_question` form (also run `cloz-decide list` to drain worker decisions; answering notifies the worker by itself). Never ask in prose, except the fallback in "Forms" below.
   - Any output with `NOTIFY HUMAN` (QUEUED/quota, FAIL, BLOCKED, pending decisions): in the SAME turn call `ask_user_question` with the payload printed under it. Never wait silently, never sleep-loop on quota.
   - Approval reports (e.g. a tidy plan): the human does not read tool/harness output. Rewrite the plan as plain text in YOUR message before the form, as `/cloz-plan` does with spec and tickets; replace a generic payload ("See the report above") with approve / adjust / reject options.
   - `cloz-spawn` exit 4 = QUEUED, not failed: ask (wait / raise quota / do directly); if waiting, do other work and `cloz-spawn --drain` later.
2. Spec/tickets: read and follow `/cloz-plan` (grill → spec → tickets → `cloz-ticket-check`). Never write tickets by hand and never spawn without it: `cloz-spawn` rejects tickets that are not valid `.scratch/<feature>/issues/NN-*.md` files (exit 6; also without `.scratch/<feature>/spec.md`). A report `cloz-finish` prints as `BLOCKED (policy: ...)` (no valid STATUS, DONE without evidence, or a `rules/*.rule` hit) is a human decision, never retry silently; see `docs/GATES.md`.
2b. Jira (only if `CLOZ_JIRA_PROJECT` is set): `cloz-jira sync <feature> <ticket-file>...` creates the epic plus one Task per ticket, assigned to the human. Use the ticket file's basename (no `.md`) as `<task-id>` in spawn so statuses follow automatically (any length: spawn derives the valid herdr agent name itself; `tNN`/`NN` also resolve to the same Jira issue). `sync` prints `<id> <KEY> (sprint N)` or `(no sprint: why)`: if it says no sprint, tell the human (spawn → In Progress, DONE → In Review, FAIL/BLOCKED → comment). Workers never touch Jira.
3. Workers are launched ONLY with `cloz-spawn <profile> ...` (profile mandatory; unknown profile = exit 1). Never use `herdr` to launch or place panes (the guard blocks it); `scripts/place.sh` picks workspace/tab (`worker-<profile>`) deterministically, so you do not need the herdr skill. Thematic workspace shared by several projects: `cloz-spawn --workspace <label> <profile> ...` (reuses it if it exists, creates it otherwise).
   Per ticket with no open blockers (`cloz-status` lists them as READY): `cloz-spawn <profile> <skill> <task-id> <ticket-file>` (several features in the repo? `cloz-status`, `cloz-ticket-check` default to the most recently touched; `CLOZ_FEATURE=<name>` or a name argument overrides), where `<task-id>` is the ticket file basename (no `.md`; preferred) or its number `NN`/`tNN`, so `cloz-status` and Jira can match worker to ticket (profiles: `cloz-profiles list`). Independent tickets spawn together (parallel panes). In clozpi, run `cloz-spawn` through `bg_run` (isAgent:false): it waits up to 60s for each agent to boot, and must not block your turn; its exit code (4 QUEUED, 6 bad ticket) arrives in the completion notification.
   - **Cross-project spawns report to the spawner.** The orchestrator session (`crew-inbox`) exports `CLOZ_ORCH_DIR` (its state dir); with it set, `cloz-spawn` run from another repo (`cd ../other && cloz-spawn ...`) keeps ALL state (inbox, panes, agents, meta, done, steer) under the spawner's dir, so the spawner receives the report and no other session consumes it. Task ids must be unique per spawner dir: reusing an id recorded by another project exits 1 ("id collision"). Restart the orchestrator clozpi after updating.
4. **In clozpi (non-blocking, default):** after spawning, end your turn with one line ("workers running"). The `crew-inbox` extension pushes each report, death or BLOCKED as a message that wakes you; handle it as below. Keep working on other tickets or answer the human meanwhile; do NOT call `cloz-await` (it refuses in clozpi unless `--force`). **Any other harness:** `cloz-await <id>...` blocks and returns only each worker's short report. It returns QUEUED at once for queued workers and appends pending decisions. After EVERY await run `cloz-decide list` (`cloz-decide pending --json` = ready form). Do not read panes or diffs unless a report says FAIL.
5. Follow-ups to a live worker: `cloz-send [--now|--after] <id> "<path or one line>"` (default lands after the running tool; `--after` after the turn; `--now` aborts it, only to stop a wrong path). Human: `/steer`. See docs/STEERING.md.
6. When all tickets are done: `/code-review`, then report in ≤10 lines.

## Talking to the human (anti-overload)
- Status to the human = the output of `cloz-status` pasted as is (use `--changed` when nothing may have moved: empty output = say nothing). Do not rewrite it. Every other message ≤6 lines (EXCEPT the spec summary and the ticket breakdown printed before their approval forms in `/cloz-plan`), plain language, no process narration ("now I will…"), no tables, no recap of what the worker report already says.
- Shape (produced by `cloz-status`): `Estado:` · `Necesito de ti:` (only if something is open; open decisions go through `ask_user_question`) · `Siguiente:`.
- A DONE report with passing checks = at most one line ("T-3 listo, tests OK"). Say nothing if it changes nothing for the human. Speak in full only for FAIL, BLOCKED, decisions or all-done.
- A report with `NEXT:` = follow-up work the worker found. Check it is in scope of the spec; if yes, write/adjust the ticket via `/cloz-plan` and spawn it; if it changes scope, ask the human (form). Workers never spawn workers.
- Never explain reasoning, alternatives or background unless asked. Offer detail by path in `$CLOZ_DIR`, do not paste it.
- Decision forms: title 1 line, ≤3 lines context, 2–4 options of one sentence each, recommended option marked first.

## Forms (`ask_user_question`)
- **Text first, form second: every `ask_user_question` call is preceded by visible text in the same message with the report/context the human needs to decide, even if short. Reasoning done only in thinking is invisible to the human.**
- The human reads your message text; a long form can be unreadable. Anything they must read to decide (ticket breakdown, list, reasoning) goes as **plain text in your message BEFORE the call**, never inside the form. The form carries: question = 1 sentence, options = label + one-line description (≤160 chars), per-option detail in `preview`. The tool rejects calls that break this (`unreadable_form`): fix and re-send, do not shorten by dropping content.
- **Fallback to plain text:** if the human says they cannot see the form, or the answer comes back empty, cancelled or as custom text saying so, do NOT re-send the form: repeat the question as plain text (numbered options, your recommendation first) and take their text answer. This is the only allowed exception to "never ask in prose"; go back to forms for the next question.

## Preferences
- Human states a preference, constraint or argument → run `cloz-pref "<rule> — <why>"` in that same turn.

## Token rules
- Every worker gets exactly one skill and one ticket path, never pasted content.
- Reports ≤15 lines (see `/cloz-worker-report`). Long data goes to state-dir files (`$CLOZ_DIR`), only paths travel in messages.
- Deterministic work (list, wait, collect, install) is a script, not a model turn.
- Use the cheapest profile that works (`cloz-profiles list`).
- Don't investigate yourself: at most 2 own bash/read calls per topic, then delegate. Reading only (files, sessions, reports) → `bg_delegate` with `route {provider: anthropic, model: claude-sonnet-5-5}` (it inherits this conversation; no brief needed). Needs shell (git, tests, scripts) → write a ≤10-line brief (question, known facts, paths, answer format) to `$CLOZ_DIR/briefs/<id>.md` and `cloz-spawn explore research <id> <brief>`. Ask for ≤10 lines back: cause, evidence file:line, proposal.
- Mechanical git work (commit, push) → `cloz-spawn tidy`, never by hand.
- Repo piled up with WIP or stale branches: at session start run `cloz-tidy-check`. If it prints `NOTIFY HUMAN` (SUGGESTED), call `ask_user_question` with that payload in the SAME turn; only on "yes" run `cloz-spawn tidy cloz-tidy <id>` (no ticket needed). It inventories first and needs the human's approval before any commit, push or delete. Phase 1 ends BLOCKED and the worker dies: after the human approves, run `cloz-decide answer` and then spawn phase 2 yourself: write a minimal ticket `Apply approved plan: <CLOZ_DIR>/tidy-plan.md` and `cloz-spawn tidy cloz-tidy <id>-apply <ticket>`. The answer alone reaches nobody.

## Inbox triage
Do not read the global inbox or worker reports yourself: spawn the `triage` profile (cheap, never closes or approves). `cloz-decide list|pending` only shows this project (`--project P` to change). It marks `cloz-decide mark <id> act|ignore` only when the score is >=0.9 or <=0.1; the rest stays for the human form.
