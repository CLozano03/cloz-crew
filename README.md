# cloz-skills — autonomous SDD with herdr

One **orchestrator** agent talks to the human (single herdr tab). All work runs in **skill-bound workers** in a separate tab (`sdd-workers-<project>`). Decisions reach the human only as one batched form.

## Setup
```bash
./install.sh     # symlinks skills/* → ~/.claude/skills, ~/.agents/skills; scripts → ~/.local/bin/sdd-*
```
Requires herdr (`HERDR_ENV=1`), `jq`, and the agent CLIs listed in `roles.conf`. Nothing is written inside project repos: state lives in `~/.local/state/sdd/<project>-<hash>/` (`inbox/`, `questions/`; override with `SDD_HOME`).

## Usage
Agents: load `skills/sdd-flow` (operator guide + reference). Humans: this README.

In the orchestrator pane (any agent), run `/orchestrate <idea>`. Unsure which skill fits → `/ask-matt`.

## Architecture
```mermaid
flowchart LR
  H([Human]) <-->|one batched form<br/>ask_user_question| O
  subgraph TAB1[Tab: orchestrator]
    O[Orchestrator<br/>/orchestrate]
  end
  subgraph TAB2[Tab: sdd-workers-project]
    W1[Worker t01<br/>role+skill+ticket]
    W2[Worker t02<br/>role+skill+ticket]
  end
  O -->|sdd-spawn role skill id ticket| W1 & W2
  W1 & W2 -->|$SDD_DIR/inbox/id.md ≤15 lines| O
  W1 -. sdd-send .-> W2
  W1 & W2 -->|$SDD_DIR/questions/*.md| Q[(questions queue)]
  Q -->|sdd-questions| O
  R[(roles.conf<br/>role → CLI/model)] --> O
```

## Flow (SDD)
```mermaid
flowchart TD
  A[Idea] --> B["/grill-with-docs<br/>human answers via form"]
  B --> C["/to-spec"] --> D["/to-tickets<br/>tickets + blocking edges"]
  D --> E{Tickets with<br/>no open blockers?}
  E -->|yes| F["sdd-spawn per ticket<br/>(parallel if independent)"]
  F --> G["sdd-await → short reports only"]
  G --> H{STATUS}
  H -->|DONE| E
  H -->|FAIL| F2[respawn with fix hint<br/>or sdd-send follow-up] --> G
  H -->|BLOCKED| Q["sdd-questions → ONE form to human"] --> F2
  E -->|none left| I["/code-review"] --> J[Report ≤10 lines]
```

## Worker lifecycle
```mermaid
sequenceDiagram
  participant O as Orchestrator
  participant S as sdd-spawn (script)
  participant HD as herdr
  participant W as Worker
  O->>S: role skill id ticket
  S->>HD: tab create/split (sdd-workers tab)
  S->>HD: agent start id --kind (from roles.conf)
  S->>HD: agent wait idle
  S->>W: prompt "/skill Read ticket. Report per /worker-report"
  W->>W: work (skill-bound, one ticket)
  W-->>O: $SDD_DIR/inbox/id.md  (awaited by sdd-await, which polls the file)
  O->>HD: pane close (sdd-await)
```

## Parts
| Piece | Role | Deterministic? |
|---|---|---|
| `skills/orchestrate` | Orchestrator loop and token rules | model |
| `skills/worker-report` | Report/question format for workers | model |
| `roles.conf` | role → agent CLI + model (cheap for bounded tasks) | config |
| `sdd-spawn` | Create pane in workers tab, start agent, send skill-bound prompt | script |
| `sdd-await` | Wait on inbox file, print report, close pane | script |
| `sdd-send` | Agent→agent message (one line or a path) | script |
| `sdd-questions` | Drain queued human questions | script |

## Conventions (token budget)
- A worker gets exactly **one skill + one ticket path**; the prompt starts with `/skill` so the slash command resolves.
- Messages carry paths or one line; bulk content lives in `$SDD_DIR` or ticket files.
- Reports ≤15 lines; the orchestrator never reads panes/diffs unless STATUS is FAIL.
- Everything mechanical is a script, not a model turn.

## Permissions
`install.sh` adds allow rules (`config/claude-allow.json`) so workers delete `/tmp/*` and the state dir without prompts and run `sdd-*` freely. Other deletes still ask.

## Known limits
- `herdr agent start` reports `agent_not_ready` while the agent boots; `sdd-spawn` tolerates it and waits for idle.
- Agent→agent messaging (`sdd-send`) delivered without error but receipt by the target is not verified end to end.
- `verify` role (pi) and the BLOCKED → form path are untested.
