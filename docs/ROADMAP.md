# Roadmap

What we want to build next and in what order. Rationale lives in [`research/rgpb-vs-cloz.md`](research/rgpb-vs-cloz.md) (Spanish); this file only tracks decisions and status. Section numbers below (§) refer to that note.

## Proposals

Effort: S / M / L. Status: shipped, decided, proposal, not doing.

| # | Name | Why | Effort | Status |
|---|------|-----|--------|--------|
| 1 | Local decision model | Free classifier for stale/triage checks, no API key. §6 | S | **shipped**: `scripts/jevos.sh`, `config/jevos.service` (not yet wired into any other script) |
| 2 | Spawn quotas and queue | Cap runaway spawns. §3 | S | **shipped**: `scripts/quota.sh`, `scripts/queue.sh` |
| 3 | Per-ticket state + `cloz-board` view | State is spread over 6 places, no single view. §5 | M | **shipped as view**: `scripts/status.sh` + `cloz-panel` render it (no separate `cloz-board`) |
| 3b | `cloz-status`: 3-line human summary read from existing state | Orchestrator wrote summaries in prose and overloaded the human. | S | **shipped**: `scripts/status.sh`, `tests/status.test.sh`. First slice of #3 (view only; the per-ticket state files and worker log are still not built) |
| 3c | Ticket gate + `cloz-plan` wrapper skill | Matt's planning skills are model-invisible, so tickets were improvised. | S | **shipped**: `scripts/ticket-check.sh`, gate in `scripts/spawn.sh`, `skills/cloz-plan/`, `tests/ticket-check.test.sh` |
| 3d | Guided tutor tour with sandbox script, human sets the pace | The static tutorial was a wall of text; a live tour in a sandbox, with a menu per lesson, is easier to follow. | S | **shipped**: `skills/cloz-tutorial/` (`SKILL.md`, `LESSONS.md`), `scripts/tutorial.sh`, `tests/tutorial.test.sh` |
| 4 | Intermediate status line | Live progress (`EMPIEZO/SIGO/ESPERO/TERMINADA`). | S | **shipped**: `scripts/progress.sh`, last line in `status.sh` (and so `cloz-panel`) |
| 5 | Stale-decision sweep by script | Decisions outlive their worker. §6 | S | **shipped**: `cloz-decide sweep` marks STALE + `stale_reason` (worker gone or DONE after asking) and archives those created 3+ days ago as `unanswered` |
| 6 | Decision survey format | Short why + example per question, batches ≤4. §4 #7 | S | **shipped**: `--why`/`--example`, `pending --json` in batches of 4, stale grouped |
| 7 | Per-role permission hooks | No enforcement by role. §4 #1 | S | **shipped** (`DENY=` in profiles, enforced by the guard) |
| 8 | Automatic reviewers, silent on OK | Reviews are manual today. §4 #2 | M | **shipped** (`finish.sh` launches `review`; `CLOZ_AUTO_REVIEW=0` opts out). A FAIL launches one fix (`CLOZ_AUTO_FIX=0` opts out) |
| 9 | Working/away mode (`cloz-mode`) | Batch decisions while human is away. §4 #5 | M | proposal |
| 10 | Post-worker watch (`candidates → verdicts → apply`) | CI, regressions, silent tickets. §4 #6 | L | proposal |
| 11 | Heartbeat outside `cloz-await` | `await` only watches while someone waits. §4 #9 | S | **shipped**: `scripts/heartbeat.sh` (ping, ping, one decision), run every 5 min by `crew-inbox.ts` (orchestrator open) or, optionally, by a per-project systemd timer (`deploy/cloz-heartbeat@.{service,timer}`; install like the dream timer: `cp deploy/cloz-heartbeat@.* ~/.config/systemd/user/; systemctl --user enable --now "cloz-heartbeat@$(systemd-escape -p "$PWD").timer"`) |
| 12 | Triage in batches | Idea queue + survey. §4 #7 | M | proposal |
| 13 | Persistent "brain" session | Only one-shot workers today. §4 #8 | L | proposal |
| 14 | Web research tooling | See open questions. | M | proposal |
| 15 | Slack, night train, tmux-name permissions, domain skills (panel shipped: `cloz-panel`, now the `dashboard/` app) | See below. | n/a | **not doing** |

## Decided

### Per-ticket state (#3, #4)

- Lives **outside the repo**, in `$CLOZ_DIR`.
- A **separate file** from the spec. The spec (`.scratch/<feature>/issues/NN.md`) stays immutable and is all the worker reads.
- Each worker **appends to its own log** ("bitácora"): append-only, dated lines such as `EMPIEZO`, `SIGO`, `ESPERO`, `TERMINADA`.
- The **orchestrator owns `status`**.
- `cloz-board` **renders a view** from those files. It is not a store.
- Goals: resume after reboot or `/clear`, live progress, hand-over between sessions.
- **Open tension:** hand-over across machines or people needs an exported snapshot (e.g. `cloz-board --export` to committable Markdown, never the source of truth).

### Stale decisions (#5)

1. A **script** goes first: worker gone, worker finished, superseded.
2. It marks the decision **STALE**; one created 3+ days ago is then archived as `unanswered`, never answered.
3. A decision model (#1) is only a **second layer**, for cases the script cannot see.

### Decision surveys (#6)

Adopt the rgpb format:
- short *why* plus an example before each question;
- recommended option first;
- batches of at most 4;
- stale items grouped in one question.

## Open questions

| Question | Notes |
|----------|-------|
| Web research tooling | Provider-agnostic candidate: the `pi-web-access` extension (**unreviewed**). A `research` profile would need `EXTENSIONS=1`; all current profiles set `EXTENSIONS=0`. |
| Permissions per role | How to enforce (#7), and whether clozpi workers can load hooks. Unverified. |
| Automatic reviewers | Trigger (after `DONE`, before close) and silence rule (#8). |

## Not taking from rgpb

Slack, night train, panel, tmux window-name permissions, domain skills.

## Suggested order

```
3 state per ticket ──┬─> 4 status line ──> 11 heartbeat
                     ├─> board view / --export
                     └─> 5 stale sweep ──> 6 survey format ──> 12 triage
7 role hooks ──> 8 auto reviewers          (independent of 3)
```

1. **#3 + #4**: unlocks status lines, `cloz-await` progress, `cloz-start` resume, hand-over.
2. **#5, #6**: small, use the new state (worker gone/finished) and `cloz-decide`.
3. **#7, then #8**: reviewers should run under role limits.
4. **#11, #9, #12**: build on state and decisions.
5. **#10, #13**: only if the earlier steps leave a real gap.

Before using a decision model on cloz data, label about 30 cases by hand; there is no data yet (§6).
