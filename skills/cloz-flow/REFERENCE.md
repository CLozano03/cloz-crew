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

## Commands
| Command | Does |
|---|---|
| `cloz-spawn [--force] <profile> <skill> <id> <ticket>` | Budget check (exit 3 over budget) → pane in workers tab → `herdr agent start` (kind/model/tools/skills from the profile) → waits idle → sends `/skill Read <ticket>…` |
| `cloz-await <id>...` | Polls `inbox/<id>.md` (`CLOZ_TIMEOUT`, default 900 s); prints it; closes the pane; reports BLOCKED / gone / timeout |
| `cloz-send <name> <msg>` | Agent-to-agent message via `herdr agent prompt`, prefixed `[from <agent>]` |
| `cloz-decide new` | Queue a decision: `--from`, `--title`, ≥2 `--opt`, optional `--urgency now\|today\|whenever` (default today), `--ctx`, `--rec`, `--default`, `--project`. Prints the id |
| `cloz-decide list [--all]` | Open decisions, most urgent first; `--all` adds answered |
| `cloz-decide answer <id> <text>` | Records the answer and moves the file to `decisions/done/` |
| `cloz-budget [--check]` | Weighted usage in the rolling window; `--check` exits 3 at `BLOCK_AT × LIMIT` |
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
| `BUDGET BLOCK` (exit 3) | Usage ≥ `BLOCK_AT × LIMIT`; wait for the window or `cloz-spawn --force` |
| `unknown profile <name>` | `cloz-profiles list`; create with `cloz-profiles new <name>` or `/profiles` |
| `agent_not_ready` on start | Agent still booting; `cloz-spawn` already tolerates it. If the pane shows a trust/login dialog, answer it once manually |
| `cloz-await`: "agent gone, no report" | Worker exited without reporting; `herdr agent list`, close its pane, re-spawn with the same id |
| `cloz-await`: BLOCKED | Worker waits on a dialog or a decision; `herdr agent read <id> --lines 30`, then `cloz-decide list` |
| `cloz-await`: timeout | Worker still running after `CLOZ_TIMEOUT`; raise it or inspect the pane |
| Worker says a skill doesn't exist | The prompt must begin with `/skill`; `disable-model-invocation` skills only resolve as slash commands |
| Worker can't write the report | claude needs `--add-dir $CLOZ_DIR` (added by `cloz-spawn`); pi (clozpi) has no such limit |
| Command not found | Run `~/cloz-crew/install.sh` |

## Token rules
One skill and one ticket per worker; reports 15 lines or fewer; paths instead of content; scripts for anything mechanical; cheapest viable role.
