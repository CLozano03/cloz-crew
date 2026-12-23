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

`pattern:` is an ERE (case-insensitive, `grep -E` syntax; what JavaScript would read differently is rejected and blocks, see `rules/README.md`), any match is a hit. `+` lines (2-4) must match, `-` lines (2-4) must not; `tests/policy.test.sh` checks every example. `rules/` and `tests/` are never scanned. `edit-outside-ticket-scope` also compares changed files with a `Scope: a/, b` line in the ticket (no line = check skipped). Real examples: `rules/force-push.rule`, `rules/secrets.rule`.

Policy base and scope of the text scan:
- **Base of the diff:** worktree workers: the commit their branch was cut from. Workers without a worktree: the working-tree snapshot stored by the spawn in `$CLOZ_DIR` (so the orchestrator's earlier WIP and untracked files are not blamed on the worker); no snapshot = `HEAD`. `CLOZ_BASE` overrides all.
- **Report text** is scanned only for editing profiles (`TOOLS` contains `edit`). Read-only profiles (review, explore, verify...) may quote rule phrases. Unknown profile = scanned. Diff, scope check and exit codes are unchanged.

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
- Review DONE: that commit is merged into `feat/<feature>` (`--no-ff`) and the worktree and branch are dropped. A branch that moved is reviewed again instead. Conflict = ticket BLOCKED, worktree kept.
- Review FAIL, BLOCKED, rejected by the gates, dead or not launched: nothing is merged, one decision is filed, no automatic fix. To accept: `cloz-wt merge <id>`, then `cloz-wt drop <id>`. A queued review waits.
- `CLOZ_AUTO_REVIEW=0` or a profile with `AUTO_REVIEW=0`: a DONE is merged at once. Worker FAIL/BLOCKED keeps the worktree.
- `cloz-wt gc`: drops finished+merged workers (never one in review), and `feat/*` branches already merged into the base with no live worker. `cloz-wt list` shows what is open. `cloz-wt drop` of one in review needs `--force`.
- `feat/<feature>` → `develop` is NOT automatic: the human merges it (PR or tidy).
- Limits: a new worktree has no `node_modules` or other untracked files; tickets are read from the main checkout by absolute path.
