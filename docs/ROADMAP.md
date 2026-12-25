# Roadmap

What we want to build next and in what order. This file only tracks decisions and status.

## Pending, in order

Effort: S / M / L.

| Order | # | Name | Why | Effort | Status |
|---|---|------|-----|--------|--------|
| 1 | 9 | Working/away mode (`cloz-mode`) | Batch decisions while the human is away. | M | proposal |
| 2 | 12 | Triage in batches | Idea queue + survey. | M | proposal. Already there: the `triage` profile, `cloz-decide score` / `mark`, the `cloz-triage` skill for external issues |
| 3 | 10 | Post-worker watch (`candidates → verdicts → apply`) | CI, regressions. | L | proposal; only if the earlier steps leave a real gap (silent workers are covered by #11) |
| 4 | 13 | Persistent "brain" session | Only one-shot workers today. | L | proposal; same condition |

No order set yet:

| Name | What is missing |
|------|-----------------|
| Memory design | Entry frontmatter, lint in `approve`, base hash, pruning by `expires`, global scope, measurement. Agreed in [DREAMING](DREAMING.md) (Spanish) |
| Decision model uses (#1) | Model step for stale decisions, profile choice, report-vs-ticket check. Label about 30 cases by hand first ([DECISION-MODEL](DECISION-MODEL.md)) |
| Web research tooling (#14) | Proposal. Provider-agnostic candidate: the `pi-web-access` extension (**unreviewed**). A research profile would need `EXTENSIONS=1`; every profile sets `EXTENSIONS=0` |
| Per-ticket state file (rest of #3) | A status file owned by the orchestrator (today `cloz-status` derives it) and a committable Markdown export for hand-over (`cloz-export` is a tar of the state) |

## Shipped

| # | What | Where |
|---|------|-------|
| 1 | Local decision model, used to score decisions and by the tidy check | `scripts/jevos.sh`, `scripts/lib/decide.mts`, `scripts/tidy-check.sh` |
| 2 | Spawn quotas and queue | `scripts/quota.sh`, `scripts/queue.sh` |
| 3, 3b | Feature view and 3-line summary (no separate `cloz-board`) | `scripts/status.sh`, `cloz-panel`, `cloz-web` |
| 3c | Ticket gate + `cloz-plan` | `scripts/ticket-check.sh`, `skills/cloz-plan/` |
| 3d | Guided tutorial in a sandbox | `skills/cloz-tutorial/`, `scripts/tutorial.sh` |
| 4 | Worker progress log (`EMPIEZO/SIGO/ESPERO/TERMINADA`) | `scripts/progress.sh` |
| 5 | Stale-decision sweep | `cloz-decide sweep` |
| 6 | Decision survey format | `cloz-decide new --why --example`, batches of 4 |
| 7 | Per-role permissions | `DENY=` in profiles, enforced by the guard |
| 8 | Automatic review before merge, one automatic fix | `scripts/lib/finish.mts` (`CLOZ_AUTO_REVIEW=0`, `CLOZ_AUTO_FIX=0` opt out) |
| 11 | Heartbeat for silent workers, also with the orchestrator closed | `scripts/heartbeat.sh`, `cloz-heartbeat on` |

## Decided

### Per-ticket state (#3, #4)

- Lives **outside the repo**, in `$CLOZ_DIR`.
- The spec (`.scratch/<feature>/issues/NN-*.md`) is not the place for state; it is what the worker reads.
- Each worker **appends to its own log** ("bitácora"): append-only, dated lines.
- The view is **rendered** from those files. It is not a store.

### Stale decisions (#5)

1. A **script** goes first: expired, worker gone, worker finished.
2. It marks the decision **STALE**; one created 3+ days ago is then archived as `unanswered`, never answered (one that expired with a default is not archived).
3. A decision model is only a **second layer**, for cases the script cannot see.

### Decision surveys (#6)

- short *why* plus an example before each question;
- recommended option first;
- batches of at most 4;
- stale items grouped in one question.

## Not doing

Slack, night train, tmux window-name permissions, domain skills.
