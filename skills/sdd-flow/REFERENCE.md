# SDD flow reference

## State and files
State dir (outside repos): `${SDD_HOME:-~/.local/state/sdd}/<project>-<hash>/` (`$SDD_DIR` in scripts, absolute path given to every worker).
- `inbox/<id>.md`: worker report. `questions/<id>-<n>.md`: queued human questions. `answers.md`: orchestrator's answers.

Report format (worker writes, ≤15 lines):
```
STATUS: DONE|FAIL|BLOCKED
CHANGED: <paths>
CHECKS: <command → result>
NOTES: <only what the orchestrator must know>
```
Question file: the question, then 2–4 options one per line, recommended first.

## Commands
| Command | Does |
|---|---|
| `sdd-spawn <role> <skill> <id> <ticket>` | pane in workers tab → `herdr agent start` (kind/model from `roles.conf`) → waits idle → sends `/skill Read <ticket>…` |
| `sdd-await <id>...` | polls `inbox/<id>.md` (`SDD_TIMEOUT`, default 900 s); prints it; closes pane; reports BLOCKED/gone/timeout |
| `sdd-send <name> <msg>` | agent→agent message via `herdr agent prompt` |
| `sdd-questions` | prints all queued questions |

## Worker status (what the orchestrator does)
```mermaid
stateDiagram-v2
  [*] --> Spawned: sdd-spawn
  Spawned --> Working: prompt sent
  Working --> Done: inbox STATUS DONE
  Working --> Failed: inbox STATUS FAIL
  Working --> Blocked: inbox STATUS BLOCKED / herdr blocked
  Blocked --> Working: sdd-send answers path
  Failed --> Working: sdd-send fix hint
  Done --> [*]: pane closed by sdd-await
```

## Who talks to whom
```mermaid
flowchart LR
  H([Human]) <-->|one form| O[Orchestrator]
  O -->|spawn: role+skill+ticket| W[Workers]
  W -->|inbox report| O
  W <-.->|sdd-send, paths only| W
  W -->|questions queue| O
```

## Troubleshooting
| Symptom | Cause / fix |
|---|---|
| `agent_not_ready` on start | agent still booting; `sdd-spawn` already tolerates it. If the pane shows a trust/login dialog, answer it once manually. |
| `sdd-await`: "agent gone, no report" | worker exited without reporting; `herdr agent list`, re-spawn with the same id after closing its pane. |
| `sdd-await`: BLOCKED | worker waits on a dialog or a question; `herdr agent read <id> --lines 30`, check `sdd-questions`. |
| Worker says a skill doesn't exist | prompt must begin with `/skill`; `disable-model-invocation` skills only resolve as slash commands. |
| Worker can't write the report | claude needs `--add-dir $SDD_DIR` (added by `sdd-spawn`); pi has no such limit. |
| Command not found | run `~/cloz-skills/install.sh`. |

## Token rules
One skill + one ticket per worker; reports ≤15 lines; paths instead of content; scripts for anything mechanical; cheapest viable role.
