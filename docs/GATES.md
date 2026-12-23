# Gates: deterministic checks around the SDD flow

Plain code first. Nothing here closes or approves anything; a gate marks, blocks a DONE, or notifies a human. Nothing is deleted. Spec: `.scratch/brief-gate/spec.md` (local, not versioned).

## What each gate checks

| Gate | Where | Checks | Result |
|---|---|---|---|
| Spec | `scripts/ticket-check.sh` (run by `cloz-spawn` first) | `.scratch/<feature>/spec.md` exists next to `issues/`, plus the ticket-shape rules in [GUIDE.md](GUIDE.md) | exit **6** |
| Report | `scripts/finish.sh` | `STATUS:` is DONE, FAIL or BLOCKED; DONE has a non-empty `EVIDENCE:`, `CHECKS:` or `COMMIT:` line | report treated as BLOCKED by policy |
| Policy | `scripts/policy-check.sh <task-id>` (run by `finish.sh` on DONE reports) | `rules/*.rule` patterns over the report and the worker diff, plus the ticket scope | blocking hit: exit **7**, DONE becomes BLOCKED by policy; warnings only: exit 0, printed with the report |
| Decision score | `scripts/decide.sh score <id>` (also run by `new`) | asks jevos "Does this decision need a human to decide?" | marks only; see below |

Exit codes: **6** = ticket or spec gate (`cloz-spawn`, `cloz-ticket-check`); **7** = blocking policy violation (`policy-check.sh`).

## Rule files (`rules/<hazard>.rule`)

One file per hazard: `skip-spec`, `edit-outside-ticket-scope`, `flow-state-in-repo`, `destroy-data`, `force-push`, `secrets`, `git-state` (stash, checkout that discards files, restore of paths not listed in `Scope:`; reset --hard and clean -f stay in `destroy-data`; restore and the worker session commands are checked in code, see `scripts/lib/policy.mts`). Line format (see `rules/README.md`):

```
description: history-rewriting push
pattern: git push( [^ ]+)* (--force|-f)( |$)
+ git push --force origin main
- git push --force-with-lease origin feat
```

`pattern:` is an ERE (case-insensitive, `grep -E` syntax; what JavaScript would read differently is rejected and blocks, see `rules/README.md`), any match is a hit. `+` lines (2-4) must match, `-` lines (2-4) must not; `tests/policy.test.sh` checks every example. `rules/`, `tests/` and `pi/tests/` are never scanned (a real secret written there is not caught either). `edit-outside-ticket-scope` also compares changed files with a `Scope: a/, b` line in the ticket (no line = check skipped). Real examples: `rules/force-push.rule`, `rules/secrets.rule`.

Policy base and scope of the text scan:
- **Base of the diff:** worktree workers: the commit their branch was cut from. Workers without a worktree: the working-tree snapshot stored by the spawn in `$CLOZ_DIR` (so the orchestrator's earlier WIP and untracked files are not blamed on the worker); no snapshot = `HEAD`. `CLOZ_BASE` overrides all.
- **Moved lines:** for diff text, a blocking rule excuses only what was already there: each use on an added line needs an equal one on a removed line of the same file (moving or re-indenting = no hit; the hit shows an added line). A new value is a new use and blocks, and so does one more use on a line that already matched. What must be equal is set by the rule's `use:` line (see `rules/README.md`): by default everything on the line before the match plus the rest of its command, so another target (also one set by an earlier `cd` or variable) blocks, as does editing anything before the match (the only thing ignored is one leading `rc=0;`, exactly; changing or adding any other number there blocks). A use moved to another file or a renamed file still blocks. Limits: one line at a time (a continuation line or the body of a multi-line private key is not compared), and what follows the match is compared only up to the next `;`, `&&`, `|` (even inside quotes). Report, session commands and `warn` rules count every match.
- **Report text** is scanned only for editing profiles (`TOOLS` contains `edit`). Read-only profiles (review, explore, verify...) may quote rule phrases. Unknown profile = scanned. Diff, scope check and exit codes are unchanged.

## What counts as a command

The session check (`git-state`, `destroy-data`) reads the bash tool calls of the worker's pi session, line by line. Text passed as an argument (`echo`, `printf`, a test helper, `git commit -m`) is judged like a command.

**Heredoc bodies** are judged too, wherever they are written: shell text is judged as commands. Workers write the report, and any file with sample commands, with the write/edit tool.

**Which session:** the newest run of the id in this state dir (by the start time in the session file name); `scripts/usage-log.sh` uses the same choice. If the runs cannot be ordered, all are judged; if the newest one is older than the id's last spawn, it is still judged. Both print a `warn: session:` line.

Known limits: a command passed by the `write` tool and run later is only judged through the diff.

## Levels

A rule with `level: warn` reports without blocking: each hit is printed as `warn: <rule>: ...`, the DONE is still merged, and the orchestrator judges it. This covers every hit of the rule (report, diff, session commands, computed checks). No level, or an unknown one, blocks.
- Warn: `git-state`, `edit-outside-ticket-scope`.
- Block: `destroy-data`, `force-push`, `secrets`, `flow-state-in-repo`, `skip-spec`.

## BLOCKED by policy

When the report gate or policy gate fails, `finish.sh` prints `STATUS: BLOCKED (policy: <reason>)`, lists only the blocking hits in the reason, calls `notify_human` (retry / direct / drop) and mirrors a comment to Jira if configured. The inbox report stays. The human decides; no gate retries or closes by itself.

## Jevos

- **Decision log:** every `cloz-decide score` appends input, score and outcome as a JSON line to `$CLOZ_HOME/decisions/log.jsonl` (state dir, never the repo). Score >=0.9 adds `escalation: act`, <=0.1 `escalation: ignore`, otherwise the human form is unchanged. Jevos down = outcome `skipped`.
- **Shadow log for the policy gate** (`$CLOZ_HOME/policy-shadow.jsonl`): ticket 04, wired in `lib/policy.mts` (one jevos score per hazard per check, in the background, via `scripts/lib/jevos-score.sh`). It only logs and never changes exit 7; jevos down = no line.
- **Triage profile:** `profiles/triage.conf` (cheap, no write/edit). Reads only its project's decisions (`cloz-decide list|pending --project P`) and may `cloz-decide mark <id> act|ignore`; it never answers.

## Bypass: `CLOZ_ANY_TICKET=1`

Skips the ticket/spec gate (prints a warning). Use it only for a deliberate one-off outside `.scratch/` that the human accepted. Do not use it to get past a missing spec: write the spec. It does not skip the report or policy gates, and `--force` does not skip it either.

## What is measured and what is not

- Gate behaviour (exit codes, BLOCKED output, log lines) is covered by `tests/ticket-check.test.sh`, `tests/finish.test.sh`, `tests/policy.test.sh`, `tests/decide.test.sh`, `tests/triage.test.sh`.
- Fixture scores in `tests/decide-cases.tsv` are **synthetic** (jevos is mocked). The accuracy `tests/decide.test.sh` prints measures the wiring, not the model.
- Jevos precision on Cloz text is **unmeasured**. The policy patterns have only their own examples as evidence, not a false-positive rate on real diffs.

## Health check
`cloz-doctor [--full]` (`scripts/doctor.sh`) checks the whole planning flow without a model: deps, command links, skills (frontmatter, referenced paths and commands), drift of Matt's originals (`skills/UPSTREAM.sha`), these gates against good/bad fixtures, guard tests; `--full` adds `tests/run.sh --all`. Exit 1 on FAIL. Run it after `install.sh` or editing a skill.

## Worktree per worker (`cloz-wt`, `scripts/wt.sh`)
A worker with the edit tool, spawned on a `.scratch/<feature>/issues/NN-*.md` ticket, runs in its own git worktree and branch, so the policy gate sees only its diff (not the orchestrator's uncommitted work). Deterministic, no LLM; escape `CLOZ_NO_WT=1`.
- `feat/<feature>`: integration branch, cut from `CLOZ_BASE_BRANCH`, else `develop`, `origin/HEAD`, `main`/`master`.
- `cloz/<feature>/<id>`: worker branch, cut from the current tip of `feat/<feature>` (sees every merged blocker). Worktree in `$CLOZ_DIR/wt/<id>`, outside the repo.
- `finish.sh`: a DONE that passes the report and policy gates is **in review**: not merged, worktree and branch kept. Leftovers are committed and the commit is recorded in `$CLOZ_DIR/review/<id>`; the review brief names branch, worktree and commit.
- Review DONE: that commit is merged into `feat/<feature>` (`--no-ff`) and the worktree and branch are dropped. A branch that moved (or a new DONE) is not merged: its verdict is dropped and the new commit gets its own review, one review at a time. Conflict = ticket BLOCKED, worktree kept.
- Review FAIL gets ONE automatic fix, whose worktree is cut from the ticket's branch (`$CLOZ_DIR/fixof/<fix>`). Its approval merges both and drops both worktrees; if the ticket was discarded meanwhile, nothing is merged and one decision is filed. Removing a queued fix files one decision on the ticket.
- BLOCKED, rejected by the gates, dead, not launched, a removed queued review, or a failed review of the fix: nothing is merged, one decision is filed. A queued review waits; if it then fails to launch, the decision is filed and it leaves the queue. A decision that cannot be filed is printed as `ERROR:`.
- Answering `accept` (`cloz-decide answer`) merges the work that decision was about (`finish.sh --accept`), never newer work; a conflict blocks the ticket. `drop` merges nothing and keeps the branch (`cloz-wt drop <id> --force` deletes it).
- A DONE blocked by policy or by a merge conflict is not done until merged.
- `finish.sh --orphans` (crew-inbox, every 5 min): work in review with no reviewer, none queued and nobody asked gets its review launched again (only the orchestrator that spawned it).
- A worker report that is FAIL, BLOCKED or rejected by the gates holds work in review: no older review merges, commits or re-reviews it, until the worker reports a passing DONE or the human merges or drops it.
- A review launched directly removes its own queued copy. `finish.sh` runs one at a time per task (`$CLOZ_DIR/locks/<id>`).
- `CLOZ_AUTO_REVIEW=0` or a profile with `AUTO_REVIEW=0`: a DONE is merged at once, unless a review of the ticket did not approve earlier work (then it is reviewed). Worker FAIL/BLOCKED keeps the worktree.
- `cloz-wt gc`: drops finished+merged workers (never one in review), and `feat/*` branches already merged into the base with no live worker. `cloz-wt list` shows what is open. `cloz-wt drop` of one in review needs `--force`.
- `feat/<feature>` → `develop` is NOT automatic: the human merges it (PR or tidy).
- Limits: a new worktree has no `node_modules` or other untracked files; tickets are read from the main checkout by absolute path.
