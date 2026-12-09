# Cloz Crew guide

Walkthrough from zero to a finished feature. Exact formats and error tables are in [REFERENCE.md](../skills/cloz-flow/REFERENCE.md).

## 1. Mental model

- **Orchestrator**: the one agent you talk to (one herdr tab). It never implements.
- **Worker**: a fresh agent in its own pane, started with **one skill and one ticket path**. It writes a short report and stops.
- **Ticket**: a file a stranger could execute alone (made by `/to-tickets`, stored in `.scratch/<feature>/issues/`).
- **State** lives outside your repo in `~/.local/state/cloz/` so project trees stay clean.

Workers are not "personalities". The skill defines what they do; the **profile** only picks the CLI, model, tools and which skills load.

## 2. Profiles (`profiles/*.conf`)

| Profile | CLI / model | Use for |
|---|---|---|
| `explore` | pi (clozpi), haiku | Reading and mapping code, bounded and cheap |
| `implement` | pi (clozpi), sonnet | Building a ticket |
| `review` | pi (clozpi), sonnet | Reviewing |
| `verify` | pi (clozpi), sonnet | Verification |

A profile is a file with `DESCRIPTION KIND MODEL TOOLS MCP EXTENSIONS CONTEXT SKILLS`. Defaults live in `profiles/`; yours go in `~/.config/cloz/profiles/` and win on the same name. Browse and edit with `/profiles` inside clozpi, or `cloz-profiles list|show|new`. Workers load only their task skill, `cloz-worker-report` and `SKILLS`, by path (smaller prompt, more cache hits; `CLOZ_ALL_SKILLS=1` disables this). Spawn independent workers together so they share the warm cache. Pick the cheapest profile that fits. `kind pi` workers start as **clozpi**: `cloz-spawn` runs `eval "$(clozpi --print-env)"` in the pane first, so herdr's `pi` resolves to the cloz-pi runtime and config. Skills are called `/skill:<name>` on pi. `kind claude` still works (its prompts need approving unless you pass `CLOZ_AGENT_ARGS`).

## 3. A feature end to end

| Step | Who | Command or skill | Result |
|---|---|---|---|
| 1. Idea | you | `/cloz-orchestrate "add X"` | Orchestrator starts its loop |
| 2. Grill | orchestrator + you | `/grill-with-docs` | Open questions arrive as one form |
| 3. Spec and tickets | orchestrator | `/to-spec`, `/to-tickets` | Tickets with blocking edges |
| 4. Spawn | orchestrator | `cloz-spawn implement /tdd t01 .scratch/x/issues/01.md` | Prints `t01 <pane>` |
| 5. Await | orchestrator | `cloz-await t01 t02` | Prints each report, closes panes |
| 6. Route | orchestrator | by STATUS (below) | Next ticket, fix hint, or form |
| 7. Close | orchestrator | `/code-review`, then report | 10 lines or fewer |

Independent tickets are spawned together (parallel panes). A ticket waits until all its blockers are DONE.

Routing by `STATUS` in the worker report:

| STATUS | Orchestrator does |
|---|---|
| `DONE` | Start the next ticket whose blockers are done |
| `FAIL` | Read only NOTES, `cloz-send <id> "<path or line>"` with a hint, `cloz-await` again |
| `BLOCKED` | Decisions round trip (section 4) |

`cloz-await` also prints `<id>: agent gone, no report`, `<id>: BLOCKED (...)` or `<id>: timeout` (default 900 s, `CLOZ_TIMEOUT`).

## 4. Decisions

Workers never ask you directly. They file a decision:

```bash
cloz-decide new --from t01 --title "Cache TTL?" --urgency today \
  --ctx "Ticket does not say how long to cache." \
  --opt "A: 5 min" --opt "B: 1 h" --rec A --default "A is used"
# prints the decision id, e.g. 20250101-120000-t01-1234
```

Fields: `from`, `title`, `urgency` (`now` | `today` | `whenever`), `ctx`, two or more `opt`, `rec`, `default`, optional `project`. The worker puts the id in NOTES and reports `STATUS: BLOCKED`.

Round trip:

1. `cloz-decide list` shows open decisions, most urgent first (`--all` adds answered ones).
2. The orchestrator reads them and asks you **one** form for all of them.
3. `cloz-decide answer <id> "<choice + reason>"` moves the file to `decisions/done/`.
4. `cloz-send <worker-id> "<path of decisions/done/<id>.md>"` tells the worker to continue.

The inbox is global: decisions from every project and agent land in one list.

## 5. Budget

`cloz-budget` adds up token usage from Claude session logs over `WINDOW_HOURS` (5), weighting by model (haiku 1, sonnet 3, opus 15) and token kind (input 1, cache write 1.25, cache read 0.1, output 5). `cloz-spawn` runs `cloz-budget --check` and refuses at `BLOCK_AT` (0.9) of `LIMIT` with exit code 3. Override with `cloz-spawn --force ...`. `LIMIT=0` means uncalibrated and never blocks. Config: `~/.config/cloz/budget.conf`.

**Gap:** this gate reads Claude Code logs only. Workers now run on pi (clozpi), so their usage is not counted and the gate effectively never blocks. Your real plan windows are in `~/.cloz-pi/agent/usage.json` (what Alt+U shows).

## 6. After a reboot

Run `cloz-start`. It prints budget, open decisions, last journal lines, live agents, timers and reports waiting per project. It changes nothing.

## 7. Learning mode

`/cloz-grill-to-learn` runs the design interview so that **you** learn:

1. Options and a short concept note are shown, **no recommendation**, plus your confidence (`guess`, `fairly sure`, `sure`).
2. After you answer, the agent reveals its recommendation and compares.
3. "Accept recommended" without a reason marks the decision `not understood`.
4. At the end: a short quiz and records in `~/learning/records/NNNN-*.md` (personal, outside the repo).

## 8. Token rules

One skill and one ticket per worker. Reports 15 lines or fewer. Send paths, never pasted content. Anything mechanical is a script. Use the cheapest role that works.

## 9. Troubleshooting

See the table in [REFERENCE.md](../skills/cloz-flow/REFERENCE.md#troubleshooting). Most common: not inside herdr (`HERDR_ENV` must be `1`) and command not found (run `~/cloz-crew/install.sh`).

Next: run `/cloz-tutorial` to practice with safe commands, or `/cloz-orchestrate <idea>` for the real thing.
