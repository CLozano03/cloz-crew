# Cloz flow reference

Walkthrough and concepts: [docs/GUIDE.md](../../docs/GUIDE.md). This file is the precise reference.

## State and files
- Per-project dir (outside repos): `${CLOZ_HOME:-~/.local/state/cloz}/<project>-<hash>/`, exported as `$CLOZ_DIR` in scripts and given to every worker as an absolute path. Contains `inbox/<id>.md` (worker reports).
- Global decisions: `${CLOZ_HOME:-~/.local/state/cloz}/decisions/<id>.md` (open) and `decisions/done/<id>.md` (answered).
- Budget config: `~/.config/cloz/budget.conf`. Profiles: `~/cloz-crew/profiles/*.conf`, overridden by `~/.config/cloz/profiles/` (`cloz-profiles list`, `/profiles` in clozpi).

Report format (worker writes, 15 lines or fewer):
```
STATUS: DONE|FAIL|BLOCKED
CHANGED: <paths>
CHECKS: <command → result>
NOTES: <only what the orchestrator must know; decision id if BLOCKED>
```

## cloz-web

`cloz-web` (`scripts/web.sh`, port `CLOZ_WEB_PORT`, default 8787, 127.0.0.1, GET only) serves a page plus `/state.json` over every project under `$CLOZ_HOME` that has an `inbox/`. Per project: `agents` (id, state, intent, last), `inbox` (open decisions of the project or unscoped, and pending messages to `human`), `waits` (`{from,to}` per pending message in `messages.jsonl`) and `nodes` (the graph: agents with a live pane plus anyone on a wait edge; idle, reviewed or dead agents are left out). A failing project returns `error`. Refreshes every 5 s.
The six states: `trabajando`, `esperando-humano`, `esperando-agente`, `bloqueado`, `listo-para-revisar`, `muerto` (one derivation, `scripts/lib/agent-state.sh`, shared with `cloz-status`).

## Commands
| Command | Does |
|---|---|
| `cloz-spawn [--force] <profile> <skill> <id> <ticket>` | Gates: budget (exit 3) and spawn quotas (exit 5); if blocked the spawn is **queued (exit 4)**. Else → pane in workers tab → `herdr agent start` (kind/model/tools/skills from the profile) → waits idle → sends `/skill Read <ticket>…` |
| `cloz-startup-bench <profile> [runs]` | Times a worker's startup (pane → idle, median of 3) for the full profile, `-ne`, and without each `-e` package/extension; writes `docs/startup-bench-<profile>-<date>.md`. By hand, no model call |
| `cloz-spawn --drain` / `--queue` | Launch queued spawns oldest first while the gates allow (stops at the first block) / list the queue |
| `cloz-quota status\|check` | Spawns last hour / 24 h and workers alive vs `MAX_SPAWN_HOUR`, `MAX_SPAWN_DAY`, `MAX_CONCURRENT` |
| `cloz-usage-now` | Live plan % (5h, 7d) from Anthropic's undocumented usage endpoint, cached 60 s; budget falls back to clozpi's `usage.json` if it fails |
| `cloz-await <id>...` | Polls `inbox/<id>.md` (`CLOZ_TIMEOUT`, default 900 s); every `CLOZ_USAGE_EVERY` s (150) re-checks the budget and, if over, warns and files one urgent decision (never kills a worker); prints it; closes the pane; reports BLOCKED / gone / timeout |
| `cloz-finish <id>` / `--dead <id>` | Post-report step shared by `cloz-await` and the clozpi `crew-inbox` extension: prints the report once (mtime marker in `done/`), Jira mirror, usage row, closes the pane. `--dead`: worker vanished, prints the NOTIFY payload |
| `cloz-send [--now\|--after] <name> <msg>` | Agent-to-agent message prefixed `[from <agent>]`: mailbox `$CLOZ_DIR/steer/<name>/` if the pi worker is live, else `herdr agent prompt` (flags ignored there). See docs/STEERING.md |
| `cloz-ticket-check [file\|dir\|feature]...` (none = current feature) | Exit 0 if every ticket is a `.scratch/<feature>/issues/NN-*.md` with `Blocked by` and a `- [ ]` checkbox, else 6 with reasons. `cloz-spawn` runs it first (exit 6). Escape: `CLOZ_ANY_TICKET=1` |
| `cloz-tutorial setup\|run <cmd>\|scenario <name>\|progress\|clean` | Sandbox and progress for the guided tutorial (`/cloz-tutorial`). Own repo and state, never starts agents. Scenarios: `done NN`, `fail NN`, `decision`, `bad-ticket`, `fix-ticket`, `reset` |
| `cloz-status [FEATURE\|ISSUES_DIR] [--detail\|--json\|--changed]` | 3-line human summary of a feature (`Estado` / `Necesito de ti` / `Siguiente`) from tickets, inbox, queue and decisions. Paste its output; do not write your own. See GUIDE.md `cloz-status` |
| `cloz-decide new` | Queue a decision: `--from`, `--title`, ≥2 `--opt`, `--type decision\|approval\|info` (approval needs `--preview FILE`), `--worker`, `--expires HOURS` (default now: none, today: 24, whenever: 72), `--supersedes ID`, optional `--urgency now\|today\|whenever` (default today), `--ctx`, `--rec`, `--default`, `--project`. Prints the id |
| `cloz-decide pending [--json]` | Open decisions as a ready `ask_user_question` payload after a `NOTIFY HUMAN` line (`cloz-await` prints it too) |
| `cloz-decide list [--all]` | Runs `sweep` first, then open decisions most urgent first (`STALE` = past expiry); `--all` adds answered/superseded |
| `cloz-decide show <id>` / `sweep` | Whole file / resolve expired `whenever` decisions with their default, mark the rest STALE (never decides `today`/`now`) |
| `cloz-decide answer <id> <text>` | Records the answer, moves the file to `decisions/done/` and messages the asking worker |
| `cloz-budget [--check]` | Weighted usage in the rolling window; `--check` exits 3 at `BLOCK_AT × LIMIT` |
| `cloz-doctor [--full]` | Health check of the planning flow without a model: deps, links, skills, drift vs `skills/UPSTREAM.sha`, gates with fixtures, guard tests; `--full` adds `tests/*.test.sh`. Exit 1 on FAIL |
| `cloz-wt <new, merge, drop, gc, list>` | One worktree+branch per worker, merged into `feat/<feature>` by `finish.sh`; `gc` cleans finished ones (see GATES.md) |
| `cloz-phase approve <step>` | Approves a `/cloz-plan` step (`spec`, `tickets`); refused unless a form was answered |
| `cloz-start` | Read-only briefing: budget, decisions, journal, agents, timers, pending reports |

`cloz-spawn` also honors `CLOZ_AGENT_ARGS` (extra CLI args for that one worker, e.g. `--permission-mode acceptEdits`).

`lib.sh` is internal (sourced by the scripts), not a command.

## Decision round trip
```mermaid
sequenceDiagram
  participant W as Worker
  participant D as cloz-decide
  participant O as Orchestrator
  participant H as Human
  W->>D: new --from id --title ... --opt A --opt B
  D-->>W: decision id
  W-->>O: inbox/id.md STATUS: BLOCKED (id in NOTES)
  O->>D: list
  O->>H: ONE ask_user_question form (all open decisions)
  H-->>O: answers
  O->>D: answer id "choice + reason"
  O->>W: cloz-send id "path of decisions/done/id.md"
```

## Worker status (what the orchestrator does)
```mermaid
stateDiagram-v2
  [*] --> Spawned: cloz-spawn
  Spawned --> Working: prompt sent
  Working --> Done: inbox STATUS DONE
  Working --> Failed: inbox STATUS FAIL
  Working --> Blocked: inbox STATUS BLOCKED / herdr blocked
  Blocked --> Working: cloz-send answer path
  Failed --> Working: cloz-send fix hint
  Done --> [*]: pane closed by cloz-await
```

## Who talks to whom
```mermaid
flowchart LR
  H([Human]) <-->|one form| O[Orchestrator]
  O -->|spawn: role+skill+ticket| W[Workers]
  W -->|inbox report| O
  W <-.->|cloz-send, paths only| W
  W -->|cloz-decide new| D[(decisions inbox)]
  D -->|cloz-decide list| O
```

## Troubleshooting
| Symptom | Cause / fix |
|---|---|
| `not inside herdr` | `HERDR_ENV` is not `1`; start your agent inside herdr |
| `BUDGET BLOCK` / `QUOTA BLOCK` | Units ≥ `BLOCK_AT × LIMIT`, plan % ≥ `BLOCK_PCT`/`BLOCK_PCT_7D`, or a spawn quota hit. `cloz-spawn` prints `QUEUED`, a `NOTIFY HUMAN` line with an `ask_user_question` payload, and exits 4; `cloz-spawn --drain` later, or `--force` to override |
| `unknown profile <name>` | `cloz-profiles list`; create with `cloz-profiles new <name>` or `/profiles` |
| `agent_not_ready` on start | Agent still booting; `cloz-spawn` already tolerates it. If the pane shows a trust/login dialog, answer it once manually |
| `cloz-await`: "agent gone, no report" | Worker exited without reporting; `herdr agent list`, close its pane, re-spawn with the same id |
| `cloz-await`: BLOCKED | Worker waits on a dialog or a decision; `herdr agent read <id> --lines 30`, then `cloz-decide list` |
| `cloz-await`: timeout | Worker still running after `CLOZ_TIMEOUT`; raise it or inspect the pane |
| Worker says a skill doesn't exist | The prompt must begin with `/skill`; `disable-model-invocation` skills only resolve as slash commands |
| Worker can't write the report | claude needs `--add-dir $CLOZ_DIR` (added by `cloz-spawn`); pi (clozpi) has no such limit |
| Command not found | Run `~/cloz-crew/install.sh` |
| clozpi asks to confirm `rm`, or Claude Code asks for an "external directory" | `CLOZ_RM_SAFE` / `cloz-claude-dirs`: see `docs/GUIDE.md` §9 |
| Foreground `sleep` blocked by `guard` | Use `bg_run` |

## Token rules
One skill and one ticket per worker; reports 15 lines or fewer; paths instead of content; scripts for anything mechanical; cheapest viable role.
