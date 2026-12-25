# Local decision model (jevos)

Cloz installs a small local model that answers typed questions about a text with a probability. It runs on your CPU: no tokens, no provider, no API key. **Status: wired in decision scoring and in the tidy check. Precision on Cloz text is unmeasured.**

## What it is

| Fact | Value | Source |
|------|-------|--------|
| Model | jevos-v5, [feder-cr/jev](https://github.com/feder-cr/jev), MIT | `scripts/jevos.sh`, repo README |
| Runtime | one binary, CPU only, `127.0.0.1:8017`, no auth unless `JEV_API_KEY` is set | repo README |
| Cost | free; ~650 MB download once, ~1 GB RAM (1.4 GB with full cache) | `jevos.sh`, README |
| Speed | 28-130 ms per call (README benchmark); 28-300 ms observed here | README, local tests |
| Not | a chat model. It scores questions; it does not write text | README |

pi also lists hosted decision models (`docs/models.md#use-decision-models` in the pi docs) and an example `examples/extensions/jev-router.ts`. Cloz uses neither: it calls the local server from shell.

## Install and operate

```bash
./install.sh                         # calls scripts/jevos.sh install (only with a user systemd)
cloz-jevos install                   # idempotent: download, sha256 check, enable service
cloz-jevos status                    # service state, enabled, URL
cloz-jevos ask "STATE" "QUESTION"    # prints P(yes), 0..1
systemctl --user status jevos
systemctl --user stop jevos
CLOZ_SKIP_JEVOS=1 ./install.sh       # skip it entirely
```

The service unit is `config/jevos.service` (`jev serve`, `Restart=on-failure`). Without a user systemd, `install.sh` warns and skips jevos; without `systemctl`, `cloz-jevos install` downloads nothing and only says to run `jev serve` yourself. Files live in `$JEVOS_HOME` (default `~/.local/share/jevos`); `JEVOS_URL` overrides the endpoint.

## Calling it from shell

```bash
cloz-jevos ask "ticket t09: PR merged, tests green" "Is the work finished?"
# 0.9...
```

Raw HTTP (what `ask` does):

```bash
curl -s http://127.0.0.1:8017/v1/systemone -H 'Content-Type: application/json' -d '{
  "model":"jev-latest","state":"TEXT",
  "questions":{"a":{"type":"noul","instructions":"Is this decision still pending?"}}}'
# {"answers":{"a":{"type":"noul","noul":0.13}}, ...}
```

| Question type | Returns | Status |
|---------------|---------|--------|
| `noul` (yes/no) | P(yes) | used by `cloz-jevos ask`; tried on 4 cases |
| `choice` (with `criteria`) | most likely option, per-option probability, `confidence` | in the repo README; unverified in Cloz |
| `score` (with `criteria`) | expected level, `confidence` | README says "early"; unverified in Cloz |

Several questions can share one request (the text is read once). Put the rule inside the question; do arithmetic in code.

## Wired: decision escalation (`scripts/decide.sh score <id>`)

`cloz-decide new` (best effort) and `cloz-decide score <id>` ask jevos "Does this decision need a human to decide?". Score ≥0.9 marks `escalation: act`; ≤0.1 marks `escalation: ignore`; in between the human form is unchanged. The decision always stays open: never closed or approved. Jevos down or error behaves as if absent (no mark, outcome `skipped`). Every input, score and outcome is appended to `$CLOZ_HOME/decisions/log.jsonl` (state dir, not the repo). `tests/decide.test.sh` runs the 30-case fixture `tests/decide-cases.tsv` with jevos mocked; its scores are synthetic, so the accuracy it prints measures the wiring, not the model. Measure for real by replacing the mock scores with `cloz-jevos ask` output.

## Wired: tidy check (`scripts/tidy-check.sh`)

`cloz-start` runs it. It counts dirty files and stale branches with git, asks jevos "Does this git repository need cleanup?" and, at P ≥0.7 (`THRESHOLD`), asks you whether to launch `tidy`. It never spawns by itself. With jevos down it prints the counts only.

`scripts/risk.py --backtest --jevos` also asks jevos, by hand, to measure it against past reviews; nothing in the flow calls it.

## Other uses

| Use | Plan | Status |
|-----|------|--------|
| Stale decisions | A script checks age first; the model second. `cloz-decide sweep` marks `STALE` and archives STALE ones 3+ days old as `unanswered` (never answers) | script check wired; model step planned |
| Triage | Route an incoming item to a queue or owner (`choice`). Role: `profiles/triage.conf` (cheap, no write/edit; `cloz-decide`, `cloz-send`). Sees only its project (`cloz-decide list/pending --project P`, default = current repo). Score ≥0.9 mark/route, ≤0.1 mark ignored, else leave for the human form; never closes or approves | profile + project filter + score step (`cloz-decide score`/`mark act|ignore`) wired |
| Profile choice | Pick a profile from ticket complexity | planned, not wired |
| Vigilance checks | Flag "does this report match the ticket?" for a human | planned, not wired |

## Rules

- **Mark or route. Never close or approve.** A probability is not a decision.
- **Conservative threshold.** Act only on clear scores (e.g. ≥0.9 or ≤0.1); tune after evaluation.
- **Uncertain goes to the human form** (`cloz-decide new`).
- If the service is down, behave as if the model did not exist.

## Evidence so far

- 4 hand-written "is this decision still pending?" cases scored correctly: 0.13, 0.91, 0.92, 0.07.
- The same stale case, reworded, scored 0.285. **Thresholds are sensitive to wording.**
- The README benchmark covers policy, fraud and patent text (jevos-v5 accuracy 0.36-0.92 across 7 tasks), not development tickets.
- No hand-labelled cases exist: the scores in `tests/decide-cases.tsv` are synthetic. Real inputs and scores accumulate in `$CLOZ_HOME/decisions/log.jsonl`, unlabelled.

**Precision on Cloz text is unmeasured. Do not rely on it for anything yet.**

## How to evaluate it

1. Pick one question, worded once (e.g. "Is this decision still pending?"). Do not reword mid-test.
2. Collect ~30 real cases (`decisions/` items, tickets), mixed yes and no.
3. Label each yourself in a file `case<TAB>label` before running the model.
4. Run `cloz-jevos ask` on each and save the score next to the label.
5. Count errors at thresholds 0.5, 0.8, 0.9. Note false "yes" (the costly kind) separately.
6. Rerun with one reworded question; if scores move a lot, do not wire it.
7. Wire a use only if false "yes" at your threshold is ~0 on the 30 cases, and keep it mark-only.
