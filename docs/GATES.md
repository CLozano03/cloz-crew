# Gates: deterministic checks around the SDD flow

Plain code first. Nothing here closes or approves anything; a gate marks, blocks a DONE, or notifies a human. Nothing is deleted. Spec: `.scratch/brief-gate/spec.md` (local, not versioned).

## What each gate checks

| Gate | Where | Checks | Result |
|---|---|---|---|
| Spec | `scripts/ticket-check.sh` (run by `cloz-spawn` first) | spec, approvals and ticket shape: [GUIDE.md](GUIDE.md#the-ticket-gate-cloz-ticket-check) | exit **6** |
| Report | `scripts/finish.sh` | `STATUS:` is DONE, FAIL or BLOCKED; DONE has a non-empty `EVIDENCE:`, `CHECKS:` or `COMMIT:` line | report treated as BLOCKED by policy |
| Policy | `scripts/policy-check.sh <task-id>` (run by `finish.sh` on DONE reports) | the worker diff adds a credential (`rules/secrets.rule`) | exit **7**, DONE becomes BLOCKED by policy |

Exit codes: **6** = ticket or spec gate (`cloz-spawn`, `cloz-ticket-check`); **7** = credential in the diff (`policy-check.sh`).

## Small path

A small task (the orchestrator classifies it, `skills/cloz-orchestrate/SKILL.md`) skips spec, breakdown and ticket approval:

- **Inline:** between `cloz-small start` and `cloz-small done` the orchestrator edits code itself. Refused: a path `scripts/risk.py` calls risky, a gitignored file (it cannot be counted), or more than 150 changed lines since the start. Sensitive-path and destructive-command checks still apply. Workers cannot use it. With none open, a code edit asks for confirmation as before.
- **One worker:** `.scratch/small-<slug>/issues/` with one ticket needs no `spec.md` or `.approved` (number, `Blocked by` and checkbox still required). A second ticket, unless it is the fix `cloz-finish` filed, brings the normal rules back for all. A high-risk diff is reviewed despite `**Review:** no`; also when the risk check cannot run.

Both leave an event (`small.start`/`small.done`; `worker.started` with `path=small`).

Known limits: shell writes (`sed -i`, `>`) are not seen; `done` then `start` resets the line count; edits sent in one batch may pass the limit together; `risk.py` reads paths and size only, a brake and not proof of low risk; `CLOZ_AUTO_REVIEW=0` still turns every review off; the 150 limit is a first guess.

## Policy gate

Only secrets block. The report text and the session commands are not scanned.
- **Diff:** the working tree, untracked files included, against the worktree branch's base; without a worktree, the snapshot taken at spawn (earlier WIP is not the worker's); else `HEAD`. `CLOZ_BASE` overrides.
- **Not scanned:** `rules/`, `tests/`, `pi/tests/`, `.scratch/`, `.pi/` (a real secret there is not caught).
- **Moved lines:** a secret removed and added again in the same file is not a hit. A new value, one more copy, or a move to another file is. One line at a time (the body of a multi-line key is not compared).
- **Scope:** changed files outside the ticket's `Scope:` line give one `note:` line, printed and put in the review brief. It never blocks.
- A check that cannot run (git fails, no pattern) blocks.

## Stopped before they run (pi guard, `pi/extensions/guard.ts`)

**Every pi worker loads it,** whatever its profile's `EXTENSIONS` says (`scripts/profiles.sh`). Claude-kind workers never load it.

- Interactive clozpi and pi workers: destructive commands (recursive delete, `drop table`, hard reset, forced clean, force and `+refspec` push, `branch -D`, checkouts and restores that discard files) need a human's confirmation, as do writes to sensitive paths (`.env`, keys, `.ssh`); workers and sessions with no UI are refused at once, with no dialog.
- Workers, refused: the profile's `DENY=`, `git stash` except `list`/`show`, `CLOZ_ANY_TICKET=1` with `cloz-spawn`, `write`/`edit` of flow state (`inbox/`, `decisions/`, `done/`, `.cloz/`) in the repo, and code writes when the profile has no `edit` tool.

It matches patterns and is not a sandbox: commands inside a script or heredoc, and shell redirections, pass.

## BLOCKED by policy

When the report gate or policy gate fails, `finish.sh` prints `STATUS: BLOCKED (policy: <reason>)`, lists the hits in the reason, calls `notify_human` (retry / direct / drop) and mirrors a comment to Jira if configured. The inbox report stays. The human decides; no gate retries or closes by itself.

## Inbox

`cloz-decide list` is the inbox: open decisions of this project (`--project P` for another), already sorted by urgency.

## Bypass: `CLOZ_ANY_TICKET=1`

Skips the ticket/spec gate and the check that every blocker is DONE (prints a warning). Use it only for a deliberate one-off outside `.scratch/`, or a blocker finished without a worker, that the human accepted. Do not use it to get past a missing spec: write the spec. It does not skip the report or policy gates, and `--force` does not skip it either.

## What is measured and what is not

- Gate behaviour (exit codes, BLOCKED output, log lines) is covered by `tests/ticket-check.test.sh`, `tests/finish.test.sh`, `tests/policy.test.sh`, `tests/decide.test.sh`, `tests/decide-project.test.sh`.
- The secret patterns have only their own examples as evidence, not a false-positive rate on real diffs.

## Health check
`cloz-doctor [--full]` (`scripts/doctor.sh`) checks the whole planning flow without a model: deps (LangGraph included), command links, skills (frontmatter, referenced paths and commands), drift of Matt's originals (`skills/UPSTREAM.sha`), these gates against good/bad fixtures, guard tests; `--full` adds `tests/run.sh --all`. Exit 1 on FAIL. Run it after `install.sh` or editing a skill.

## Worktree per worker (`cloz-wt`, `scripts/wt.sh`)
A worker with the edit tool (or claude-kind), spawned on a `.scratch/<feature>/issues/NN-*.md` ticket, runs in its own git worktree and branch, so the policy gate sees only its diff (not the orchestrator's uncommitted work). Deterministic, no LLM; escape `CLOZ_NO_WT=1`.
- `feat/<feature>`: integration branch, cut from `CLOZ_BASE_BRANCH`, else `develop`, `origin/HEAD`, `main`/`master`.
- `cloz/<feature>/<id>`: worker branch, cut from the current tip of `feat/<feature>` (sees every merged blocker). Worktree in `$CLOZ_DIR/wt/<id>`, outside the repo.
- `finish.sh`: a DONE that passes the report and policy gates is **in review**: not merged, worktree and branch kept. Leftovers are committed and the commit is recorded in `$CLOZ_DIR/review/<id>`; the review brief names branch, worktree and commit.
- Review DONE: that commit is merged into `feat/<feature>` (`--no-ff`) and the worktree and branch are dropped. A branch that moved (or a new DONE) is not merged: its verdict is dropped and the new commit gets its own review, one review at a time. Conflict = ticket BLOCKED, worktree kept.
- Review FAIL gets ONE automatic fix, whose worktree is cut from the ticket's branch (`$CLOZ_DIR/fixof/<fix>`). Its approval merges both and drops both worktrees; if the ticket was discarded meanwhile, nothing is merged and one decision is filed. Removing a queued fix files one decision on the ticket.
- The automatic fix needs a ticket: work launched from a free brief (`explore`, `research`) files a decision instead.
- BLOCKED, rejected by the gates, dead, not launched, a removed queued review, or a failed review of the fix: nothing is merged, one decision is filed. A queued review waits; if it then fails to launch, the decision is filed and it leaves the queue. A decision that cannot be filed is printed as `ERROR:`.
- Answering `accept` (`cloz-decide answer`) merges the work that decision was about (`finish.sh --accept`), never newer work; a conflict blocks the ticket. `drop` merges nothing and keeps the branch (`cloz-wt drop <id> --force` deletes it).
- A DONE blocked by policy or by a merge conflict is not done until merged.
- `finish.sh --orphans` (crew-inbox, on start and every 5 min): ends what a killed finish left half done (GUIDE.md, "What happens to a report"); work in review with no reviewer, none queued and nobody asked gets its review launched again (only the orchestrator that spawned it).
- A worker report that is FAIL, BLOCKED or rejected by the gates holds work in review: no older review merges, commits or re-reviews it, until the worker reports a passing DONE or the human merges or drops it.
- A review launched directly removes its own queued copy. `finish.sh` runs one at a time per task (`$CLOZ_DIR/locks/<id>`).
- `CLOZ_AUTO_REVIEW=0`, a profile with `AUTO_REVIEW=0` or a ticket's `**Review:** no (reason)` (not with a `RISK:` line): a DONE is merged at once, unless a review of the ticket did not approve earlier work (then it is reviewed). Worker FAIL/BLOCKED keeps the worktree.
- `cloz-wt gc`: drops finished+merged workers (never one in review), and `feat/*` branches already merged into the base with no live worker. `cloz-wt list` shows what is open. `cloz-wt drop` of one in review, or with uncommitted changes, needs `--force`.
- `feat/<feature>` → `develop` is NOT automatic: the human merges it (PR or tidy).
- Limits: a new worktree has no `node_modules` or other untracked files (a worker that runs the graph in its worktree does `npm ci --ignore-scripts --omit=dev --prefix scripts/lib/graph`, and `node scripts/lib/graph/bundle.mjs` for the faster bundle); tickets are read from the main checkout by absolute path.
