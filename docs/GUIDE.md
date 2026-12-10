# Cloz Crew guide

Walkthrough from zero to a finished feature. Exact formats and error tables are in [REFERENCE.md](../skills/cloz-flow/REFERENCE.md).

## 1. Mental model

- **Orchestrator**: the one agent you talk to (one herdr tab). It never implements.
- **Worker**: a fresh agent in its own herdr pane, started with **one skill and one ticket path**. It writes a short report and stops.
- **Workers tab**: each project has its own herdr workspace (label = project dir name; reused if it exists, created otherwise). `cloz-spawn` puts every worker of a project in that workspace's `cloz-workers` tab (created on first spawn, one pane per worker, never in the orchestrator's tab). `cloz-await` closes a pane once its report is read.
- **Ticket**: a file a stranger could execute alone (made by `/to-tickets`, stored in `.scratch/<feature>/issues/`).
- **State** lives outside your repo (see [section 10](#10-where-state-lives)) so project trees stay clean.

Workers are not "personalities". The skill defines what they do; the **profile** only picks the CLI, model, tools and which skills load.

## 2. Profiles

Files in `profiles/*.conf`. Yours go in `~/.config/cloz/profiles/` and win on the same name (`CLOZ_PROFILES_DIR` changes that dir).

| Profile | CLI / model | Use for |
|---|---|---|
| `explore` | pi (clozpi), haiku | Read-only exploration and research |
| `implement` | pi (clozpi), sonnet | Building a ticket (edits code, runs tests) |
| `review` | pi (clozpi), sonnet | Reviewing changes |
| `verify` | pi (clozpi), sonnet | Running checks, reporting evidence |

- Keys: `DESCRIPTION KIND MODEL TOOLS MCP EXTENSIONS CONTEXT SKILLS` (`KIND` is `pi` or `claude`).
- Manage: `cloz-profiles list|show <name>|new <name> [from]`, or `/profiles` inside clozpi.
- Pick the cheapest profile that fits.
- `kind pi` workers start as **clozpi**: `cloz-spawn` runs `eval "$(clozpi --print-env)"` in the pane first, so herdr's `pi` resolves to the cloz-pi runtime. Skills are called `/skill:<name>`.
- `kind claude` still works; its prompts need approving unless you pass `CLOZ_AGENT_ARGS`.
- pi workers load only their task skill, `cloz-worker-report` and the profile's `SKILLS`, by path (smaller prompt, more cache hits). `CLOZ_ALL_SKILLS=1` disables this; `CLOZ_SKILLS_DIR` moves the skills dir (default `~/.agents/skills`).
- Spawn independent workers together so they share the warm cache.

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
| `FAIL` | Read only NOTES, `cloz-send <id> "<path or line>"` with a hint, `cloz-await` again (steering: [STEERING.md](STEERING.md)) |
| `BLOCKED` | Decisions round trip (section 4) |

`cloz-await` also prints `<id>: agent gone, no report`, `<id>: BLOCKED (...)` or `<id>: timeout` (default 900 s, `CLOZ_TIMEOUT`).

### `cloz-spawn` exit codes

`cloz-spawn <profile> <skill> <id> <ticket>` needs herdr (`HERDR_ENV=1`).

| Code | Meaning | What to do |
|---|---|---|
| 0 | Worker launched, prints `<id> <pane>` | `cloz-await <id>` |
| 3 | Budget gate (only seen while draining, see below) | Wait for the window to reset |
| 4 | Gate blocked: spawn **queued**, prints `QUEUED ...` | Later: `cloz-spawn --drain` |
| 5 | Spawn quota (only seen while draining) | Wait, or raise `MAX_*` |
| 1 | Not in herdr, unknown profile, missing skill, worker not idle in 60 s | Fix and re-run |

Details: a normal spawn that hits the budget (3) or quota (5) gate is queued and exits **4**; 3 and 5 are what the same gates return when queuing is off (`--drain` uses that internally). `--force` skips the gates.

Queue commands:

| Command | Does |
|---|---|
| `cloz-spawn --queue` (= `cloz-queue list`) | Lists queued spawns: id, profile, skill, project, reason |
| `cloz-spawn --drain` (= `cloz-queue drain`) | Launches queued spawns oldest first, stops at the first gate that still blocks; drops entries whose ticket file is gone |

Nothing drains by itself: run `--drain` (or let the orchestrator) after the limit resets. Details: [REFERENCE.md](../skills/cloz-flow/REFERENCE.md#commands).

## 4. Decisions

Workers never ask you directly. They file a decision:

```bash
cloz-decide new --from t01 --title "Cache TTL?" --urgency today \
  --ctx "Ticket does not say how long to cache." \
  --opt "A: 5 min" --opt "B: 1 h" --rec A --default "A is used"
# prints the decision id, e.g. 20250101-120000-t01-1234
```

The worker puts the id in NOTES and reports `STATUS: BLOCKED`.

| Command | Does |
|---|---|
| `new` | Files a decision, prints its id |
| `list [--all]` | Open decisions, most urgent first; runs `sweep` first; `--all` adds answered/superseded |
| `show <id>` | Whole file (open or done) |
| `answer <id> "<text>"` | Records the answer, moves the file to `decisions/done/`, messages the asking worker if alive |
| `sweep` | Handles expired decisions (below) |

| Field | Values |
|---|---|
| `--type` | `decision` (pick an option, 2+ `--opt`), `approval` (yes/no on an artifact, needs `--preview FILE`), `info` (FYI, human acks) |
| `--urgency` | `now`, `today` (default), `whenever`; sorts the list |
| `--expires HOURS` | Default: `now` never, `today` 24, `whenever` 72 |
| `--default TEXT` | What happens if ignored; used by `sweep` only for `whenever` |
| `--supersedes ID` | Closes an older open decision as `superseded`, pointing to the new one |

Other flags: `--rec`, `--ctx`, `--project`, `--worker` (agent to notify, defaults to `--from`).

**Expiry and STALE.** After `expires_at`, `sweep` answers a `whenever` decision that has a default with that default. Anything else is marked `STALE` in `list` and stays open. `sweep` never decides `today`/`now` for you.

> **Known gap:** a decision becomes STALE only by expiry time. It is not yet detected when its worker is gone or finished. See `docs/ROADMAP.md`.

Round trip:

1. `cloz-decide list` shows open decisions.
2. The orchestrator reads them and asks you **one** form for all of them.
3. `cloz-decide answer <id> "<choice + reason>"` moves the file to `decisions/done/` and messages the worker.
4. If the worker was not alive to be messaged, `cloz-send <worker-id> "<path of decisions/done/<id>.md>"` tells it to continue.

### Steering a running worker

`cloz-send <id> "<msg>"` (or `/steer <id> <msg>` in clozpi) lands after the worker's current tool; `--after` waits for the end of its turn; `--now` aborts the running tool first (destructive). Details: [STEERING.md](STEERING.md).

The inbox is global: decisions from every project and agent land in one list.

## 5. Budget, quotas, queue, live usage

Every `cloz-spawn` checks these gates (exit codes in section 3). Config: `~/.config/cloz/budget.conf`. Key names and formats: [REFERENCE.md](../skills/cloz-flow/REFERENCE.md#commands).

| Command | Shows / does | Gate |
|---|---|---|
| `cloz-budget [--check]` | Weighted token units over `WINDOW_HOURS` (5) from Claude Code logs and pi sessions, plus plan % | `--check` exits 3 at `BLOCK_AT` (0.9) of `LIMIT`, or plan 5h % >= `BLOCK_PCT` (90), or 7d % >= `BLOCK_PCT_7D` (95) |
| `cloz-usage-now` | Live plan % (5h, 7d) from Anthropic's undocumented usage endpoint, using the pi login token; cached 60 s | Feeds `cloz-budget`; if it fails, budget uses clozpi's `usage.json` when younger than `USAGE_MAX_AGE_MIN` (30) |
| `cloz-quota status\|check` | Spawns last hour / 24 h and workers alive | `check` exits 5 over `MAX_SPAWN_HOUR` (8), `MAX_SPAWN_DAY` (60) or `MAX_CONCURRENT` (4) |
| `cloz-queue list\|drain` | Spawns waiting for a gate (same as `cloz-spawn --queue` / `--drain`) | n/a |

- Weights: haiku 1, sonnet 3, opus 15; token kinds input 1, cache write 1.25, cache read 0.1, output 5.
- `LIMIT=0` means uncalibrated: the units gate never blocks.
- While waiting, `cloz-await` re-checks every `CLOZ_USAGE_EVERY` s (150). If a limit is hit mid-run it warns and files one `now` decision (wait / stop-low / force). It never kills a worker.
- Override one spawn with `cloz-spawn --force ...`.
- The plan % is account-wide; the weighted units are exact but only see this machine.

## 6. After a reboot

Run `cloz-start`. It prints budget and quota, queued spawns, open decisions, the last journal lines, live agents, timers and reports waiting per project. It changes nothing. Then `cloz-spawn --drain` if the queue is not empty.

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

## 10. Where state lives

Root is `${CLOZ_HOME:-~/.local/state/cloz}` (`$S`). Per-project dir `$CLOZ_DIR` = `$S/<project>-<hash>/`, where hash is a checksum of the repo path.

| Path | Written by | Holds | Lifetime |
|---|---|---|---|
| `$CLOZ_DIR/inbox/<id>.md` | worker | Its report | Kept; never deleted by the scripts. `cloz-await` only reads it. `cloz-start` counts these |
| `$CLOZ_DIR/meta/<id>.json` | `cloz-spawn` (via `usage-log start`) | Profile, skill, plan % at spawn | Kept |
| `$S/decisions/<id>.md` | `cloz-decide new` | Open decision | Until answered, superseded or swept |
| `$S/decisions/done/<id>.md` | `cloz-decide answer` / `sweep` / `--supersedes` | Answered or superseded decision | Kept |
| `$S/queue/<ts>-<id>.json` | `cloz-spawn` (via `cloz-queue add`) | Blocked spawn request | Until launched by `--drain`, or dropped when its ticket is gone |
| `$S/spawns.jsonl` | `cloz-spawn` (via `cloz-quota record`) | One line per launched worker | Append-only; quotas read the last 24 h |
| `$S/usage-live.json` | `cloz-usage-now` | Cached live plan % | Overwritten, 60 s cache |
| `~/.local/state/cloz/usage.jsonl` | `cloz-await` (via `usage-log record`) | Per-worker cost row | Append-only. Path is `CLOZ_USAGE_LOG`, not `CLOZ_HOME` |
| `$S/journal.md` | unverified: no script writes it | Read by `cloz-start` (last 15 lines) | n/a |

Not in `$S`: `~/.config/cloz/budget.conf` and `~/.config/cloz/profiles/` (your config), `~/.cloz-pi/agent/` (clozpi sessions, `auth.json`, `usage.json`).

Next: run `/cloz-tutorial` to practice with safe commands, or `/cloz-orchestrate <idea>` for the real thing.
