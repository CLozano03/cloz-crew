# Cloz Crew

Autonomous multi-agent development with herdr. One **orchestrator** agent is the only one that talks to you. It turns an idea into tickets and hands each ticket to a **worker**: a fresh agent bound to exactly one skill and one ticket. Workers report back in 15 lines or fewer, and anything that needs your judgment reaches you as one batched form.

## Quickstart

1. Install: `~/cloz-crew/install.sh` (links skills and `cloz-*` commands, merges allow rules into `~/.claude/settings.json`).
2. Open a terminal **inside herdr**, in the git repo you want to work on.
3. In your agent, run `/cloz-orchestrate <your idea>`.
4. Answer the single form it shows (it batches every open question).
5. Read the final report (10 lines or fewer). Workers ran in the `cloz-workers-<project>` tab.

New here? Run `/cloz-tutorial` and the agent will teach you step by step.

## Which doc do I read?

| I want to... | Read |
|---|---|
| Understand the idea and run a feature end to end | [docs/GUIDE.md](docs/GUIDE.md) |
| Look up a command, file format or error | [skills/cloz-flow/REFERENCE.md](skills/cloz-flow/REFERENCE.md) |
| Be taught interactively | `/cloz-tutorial` |
| Know what an agent must do when operating the flow | [skills/cloz-flow/SKILL.md](skills/cloz-flow/SKILL.md) |
| Use or change **clozpi** (the pi harness: Vim, topbar, usage panel) | [pi/README.md](pi/README.md) |
| See what is copied from gentle-pi and how to update it | [pi/VENDORED.md](pi/VENDORED.md) |

## Skills

| Skill | Who uses it | Purpose |
|---|---|---|
| `cloz-orchestrate` | orchestrator | The loop: decisions, tickets, spawn, await, route, close |
| `cloz-flow` | orchestrator | Operator guide: preconditions, routing by STATUS, rules |
| `cloz-worker-report` | every worker | Report format and how to ask for a human decision |
| `cloz-grill-to-learn` | you + agent | Design interview where you answer before seeing the recommendation |
| `cloz-tutorial` | you + agent | Interactive tour of Cloz Crew |

## Commands

| Command | Does |
|---|---|
| `cloz-spawn <role> <skill> <id> <ticket>` | Start a worker in the workers tab (checks the budget first) |
| `cloz-await <id>...` | Wait for each worker's report, print it, close the pane |
| `cloz-send <agent> <msg>` | Agent-to-agent message (one line or a path) |
| `cloz-decide new\|list\|answer` | Global inbox of human decisions |
| `cloz-budget [--check]` | Weighted token usage in the rolling window |
| `cloz-profiles list\|show\|new` | Worker profiles (also `/profiles` in clozpi) |
| `cloz-start` | Read-only briefing after a reboot |

Profiles (`profiles/*.conf`): `explore` (haiku), `implement`, `review` and `verify` (sonnet). Each sets model, tools, extra skills and whether MCP/extensions/context load, so workers start small and share a cacheable prefix. Add or change yours in `~/.config/cloz/profiles/` (they win on same name): `/profiles` inside clozpi, or `cloz-profiles list|show|new`. Workers run as **clozpi** (`KIND=pi`); `KIND=claude` is still supported.

## How it fits together

```mermaid
flowchart LR
  H([You]) <-->|one batched form| O[Orchestrator<br/>/cloz-orchestrate]
  O -->|cloz-spawn profile skill id ticket| W[Workers<br/>cloz-workers tab]
  W -->|inbox/id.md, 15 lines max| O
  W -->|cloz-decide new| D[(decisions inbox)]
  D -->|cloz-decide list| O
  O -->|cloz-decide answer + cloz-send path| W
  R[(profiles)] --> O
```

## Repository layout

| Path | What |
|---|---|
| `scripts/` | The `cloz-*` commands, installed as `~/.local/bin/cloz-<name>` (`lib.sh` is internal) |
| `skills/` | The five cloz skills |
| `profiles/` | Worker profiles: `explore`, `implement`, `review`, `verify` |
| `config/` | Allow rules and extra directories that `install.sh` merges into `~/.claude/settings.json` |
| `docs/` | The guide |
| `pi/` | **clozpi**, the pi harness the workers run on; see [pi/README.md](pi/README.md) |

## Known limits

- The `verify` role (pi), the BLOCKED → form → answer path and `cloz-send` delivery are **not tested end to end**.
- The flow relies on skills that live outside this repo: `/grill-with-docs`, `/to-spec`, `/to-tickets`, `/code-review`.
- The budget gate only measures Claude Code logs; workers now run on pi, so they are **not counted** until the gate reads pi usage (see GUIDE, Budget).
- `herdr agent start` reports `agent_not_ready` while an agent boots; `cloz-spawn` tolerates it and waits for idle.

Next: read [docs/GUIDE.md](docs/GUIDE.md).
