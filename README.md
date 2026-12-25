<div align="center">

# Cloz Crew

**Describe a feature once. A crew of small, focused agents builds it, and only bothers you when your judgment matters.**

![Node](https://img.shields.io/badge/node-%E2%89%A5%2022.18-339933?logo=nodedotjs&logoColor=white)
![Runs on herdr](https://img.shields.io/badge/runs%20on-herdr-5A67D8)
![Harness](https://img.shields.io/badge/harness-clozpi-8A2BE2)
![Local decision model](https://img.shields.io/badge/decision%20model-local%20CPU-F59E0B)

[Quickstart](#quickstart) · [How it works](#how-it-works) · [Features](#what-makes-it-different) · [Docs](docs/README.md)

</div>

---

Autonomous multi-agent development with herdr. One **orchestrator** agent is the only one that talks to you. It turns an idea into tickets and hands each ticket to a **worker**: a fresh agent bound to exactly one skill and one ticket.

| | |
|---|---|
| 🎯 **One conversation** | Everything that needs your judgment reaches you as one batched form. |
| 🧩 **Small contexts** | One skill and one ticket per worker. Fewer tokens come from focus, not from clever prompts. |
| 📝 **Short reports** | Workers report back in 15 lines or fewer. |
| 🚦 **Guard rails in code** | Budget, spawn quotas, ticket gate and automatic review are scripts, not prompt promises. |

## Quickstart

New here? Read [docs/TUTORIAL.md](docs/TUTORIAL.md) first (Spanish, with a safe sandbox practice), or run `/cloz-tutorial` and the agent teaches you step by step.

1. Install [herdr](https://herdr.dev) and Node 22.18 or newer, then `git clone https://github.com/CLozano03/cloz-crew ~/cloz-crew && ~/cloz-crew/install.sh` (runs `bootstrap.sh`; `--check` only reports missing tools; without user systemd it skips jevos). It links skills and `cloz-*` commands, downloads the third-party skills at the commits in `config/skills.lock` (only those you do not have), merges allow rules into `~/.claude/settings.json`, links `clozpi`, installs the pi runtime, and sets up the local decision model `jevos` as a systemd user service (~650 MB download once; skip with `CLOZ_SKIP_JEVOS=1`).
2. Open a terminal **inside herdr**, in the git repo you want to work on.
3. In your agent, run `/cloz-orchestrate <your idea>`.
4. Answer the single form it shows (it batches every open question).
5. Read the final report (10 lines or fewer). Workers ran in the project's own herdr workspace (label = project dir name, created if missing), tabs `worker-<profile>` (one per profile).

```text
/cloz-orchestrate add dark mode to the settings page
```

## How it works

```mermaid
flowchart LR
  H([You]) <-->|one batched form| O[Orchestrator<br/>/cloz-orchestrate]
  O -->|cloz-spawn profile skill id ticket| G{budget + quota gate}
  G -->|ok| W[Workers<br/>worker-<profile> tabs]
  G -.->|blocked| Q[(queue)]
  W -->|inbox/id.md, 15 lines max| O
  W -->|cloz-decide new| D[(decisions inbox)]
  D -->|cloz-decide list| O
  O -->|cloz-decide answer + cloz-send path| W
  R[(profiles)] --> O
```

### A ticket, start to finish

```mermaid
sequenceDiagram
  actor You
  participant O as Orchestrator
  participant W as Worker
  participant R as Reviewer
  You->>O: /cloz-orchestrate "add X"
  O->>You: one form with every open question
  You->>O: answers
  O->>W: one skill + one ticket
  W->>O: report (15 lines max)
  O->>R: review the change
  R->>O: pass, or one automatic fix
  O->>You: final report (10 lines max)
```

## What makes it different

- **Budget gate, spawn quotas, queue.** `cloz-spawn` checks weighted token use and plan window % (`cloz-budget`), then spawn limits (`cloz-quota`). Blocked spawns wait in `cloz-queue`; an open orchestrator launches them in order (by hand: `cloz-spawn --drain`).
- **Profiles.** `explore`, `implement`, `review`, `verify` fix model, tools, context and preloaded skills per role (`implement` = `cloz-implement` + `tdd` + `ponytail`), so workers start small. `docs`, `security` and `migrate` cover documentation, read-only security review and cheap mechanical changes. Workers are named `<profile>-<id>` in herdr. `tidy` cleans git state (WIP, push, merged branches) in two phases and asks approval before changing anything.
- **One decision inbox.** `cloz-decide` has urgency, expiry, `--supersedes` and `sweep`: expired low-urgency items take their default, the rest become STALE and, 3 days after they were created, are archived as `unanswered` (text kept; one with a default stays). Never decides `now`/`today` by itself.
- **Automatic review, one automatic fix.** A finished ticket gets a review worker and is merged into its feature branch only when the review approves it. If the review fails, you decide (work without its own worktree gets one automatic fix first). Turn off with `CLOZ_AUTO_REVIEW=0` / `CLOZ_AUTO_FIX=0`.
- **clozpi.** The pi harness workers run on: Vim prompt (via @jadelclemens/pi-vim), topbar, usage panel, destructive-command guard.
- **Local decision model.** `jevos` (`cloz-jevos`) answers yes/no probabilities on CPU at `127.0.0.1:8017`. No provider, no API key.

## Which doc do I read?

| I want to... | Read |
|---|---|
| Browse all documentation | [docs/README.md](docs/README.md) |
| Understand the idea and run a feature end to end | [docs/GUIDE.md](docs/GUIDE.md) |
| Look up a command, file format or error | [docs/REFERENCE.md](docs/REFERENCE.md) |
| Know what an agent must do when operating the flow | [skills/cloz-orchestrate/SKILL.md](skills/cloz-orchestrate/SKILL.md) |
| Be taught interactively | `/cloz-tutorial` |
| Run it in Docker or on a server | [docs/DOCKER.md](docs/DOCKER.md) |
| Use or change **clozpi** | [pi/README.md](pi/README.md) |
| See what is copied from gentle-pi and how to update it | [pi/VENDORED.md](pi/VENDORED.md) |
| Understand the local decision model | [docs/DECISION-MODEL.md](docs/DECISION-MODEL.md) |
| See what is planned next | [docs/ROADMAP.md](docs/ROADMAP.md) |

## Skills

<details>
<summary>Show the skills</summary>

| Skill | Who uses it | Purpose |
|---|---|---|
| `cloz-orchestrate` | orchestrator | The loop: decisions, tickets, spawn, await, route, close |
| `cloz-plan` | orchestrator | Idea to spec and valid tickets: grill, `cloz-spec`, `cloz-tickets`, check; text, form, `cloz-phase approve` per step |
| `cloz-worker-report` | every worker | Report format and how to ask for a human decision |
| `cloz-tidy` | `tidy` worker | Git cleanup in two phases, approval before changes |
| `cloz-spec`, `cloz-tickets`, `cloz-implement`, `cloz-handoff`, `cloz-triage`, `cloz-wayfinder` | you / flow | Trimmed copies of Matt Pocock's human-only skills (originals hashed in `skills/UPSTREAM.sha`) |
| `cloz-grill-to-learn` | you + agent | Default design interview: it teaches, you reason through 1-2 key decisions, then it recommends |
| `cloz-tutorial` | you + agent | Interactive tour of Cloz Crew |

</details>

## Commands

<details>
<summary>Show every <code>cloz-*</code> command</summary>

| Command | Does |
|---|---|
| `cloz-spawn <role> <skill> <id> <ticket>` | Start a worker in the workers tab (budget and quota gates; `--drain` launches queued spawns) |
| `cloz-serve <name> <command>` \| `list` \| `stop <name>` | Long-lived servers in their own pane (tab `servers`); survive a session change |
| `cloz-await <id>...` | Wait for each worker's report, print it, close the pane |
| `cloz-send [--now\|--after] <agent> <msg>` | Agent-to-agent message (one line or a path). Live pi workers get it through a mailbox; `--now` interrupts. See [docs/STEERING.md](docs/STEERING.md). In clozpi: `/steer <id> [--now\|--after] <text>` |
| `cloz-decide new\|list\|show\|answer\|sweep` | Global inbox of human decisions |
| `cloz-budget [--check]` | Weighted token usage in the rolling window |
| `cloz-quota check\|record\|status` | Spawn limits: per hour, per day, concurrent |
| `cloz-ticket-check [file\|dir\|feature]` | Gate: tickets must come from `cloz-tickets` and `spec.md` must exist (`cloz-spawn` exit 6). Report and policy gates in `cloz-finish`: [docs/GATES.md](docs/GATES.md) |
| `cloz-doctor [--full]` | Health check of the planning flow: deps, links, skills, upstream drift, gates, guard tests |
| `cloz-phase approve <step>` | Records approval of a `/cloz-plan` step (refused unless a form was answered) |
| `cloz-tutorial ...` | Sandbox and progress behind `/cloz-tutorial` (guided tour) |
| `cloz-status [feature\|dir]` | 3-line human summary of a feature, built from existing state |
| `cloz-progress <id> EMPIEZO\|SIGO\|ESPERO\|TERMINADA "<line>"` | Worker progress log; the last line shows in `cloz-status` and `cloz-panel` |
| `cloz-queue add\|list\|drain` | Spawns that were blocked, oldest first; drained by an open orchestrator |
| `cloz-panel [stop\|status]` | Web dashboard on 127.0.0.1:8780 (same as `cloz-dashboard`) |
| `cloz-jira epic\|sync\|move\|comment ...` | Optional Jira mirror of the tickets; never blocks the flow |
| `cloz-wt new\|merge\|drop\|gc\|list` | One git worktree and branch per worker, merged into `feat/<feature>` once reviewed |
| `cloz-dream run\|due\|approve <patch>` | Memory consolidation outside the flow; see [docs/DREAMING.md](docs/DREAMING.md) |
| `cloz-usage-now` | Live plan usage (5h / 7d) as one JSON line |
| `cloz-usage-log snap\|start\|record\|report` | Dataset of what each worker costs |
| `cloz-jevos install\|status\|ask` | Local decision model |
| `cloz-tidy-check [repo]` | One line: does this repo need the `tidy` profile? Git counts scored by the local model; only suggests (shown by `cloz-start`) |
| `cloz-profiles list\|show\|new` | Worker profiles (also `/profiles` in clozpi) |
| `cloz-start` | Read-only briefing after a reboot |
| `clozpi` | The pi harness |

More commands and exact flags: [docs/REFERENCE.md](docs/REFERENCE.md#commands).

Profiles live in `profiles/*.conf`; yours in `~/.config/cloz/profiles/` win on same name. Workers run as clozpi (`KIND=pi`); `KIND=claude` is still supported.

</details>

## Repository layout

<details>
<summary>Show the folders</summary>

| Path | What |
|---|---|
| `scripts/` | The `cloz-*` commands, installed as `~/.local/bin/cloz-<name>` (`lib.sh` is internal). `cloz-decide` and `cloz-status` are TypeScript in `scripts/lib/*.mts`, run by Node without a build; the `.sh` files only launch them |
| `tests/` | Shell tests. `tests/run.sh` runs them in parallel; `--all` adds the slow worker-launch test, which otherwise runs only when launching changed. clozpi tests: `pi/scripts/test.sh` |
| `dashboard/` | The web dashboard behind `cloz-panel` |
| `skills/` | The cloz skills (orchestrate, plan, worker-report, tidy, tutorial, grill-to-learn) and trimmed copies of Matt's human-only ones |
| `profiles/` | Worker profiles: `explore`, `implement`, `review`, `verify`, `tidy`, `triage`, `docs`, `security`, `migrate` |
| `config/` | Allow rules, extra directories and the `jevos` service unit |
| `docs/` | Guide, decision model, roadmap, research |
| `pi/` | **clozpi**, the pi harness; see [pi/README.md](pi/README.md) |

</details>

## Known limits

- The `verify` role is **not tested end to end**. The BLOCKED → form → answer → mailbox path is covered with a mocked herdr (`tests/blocked-path.test.sh`); real herdr and a live pi worker are not.
- The flow relies on skills outside this repo: `grilling`, `domain-modeling`, `tdd`, `code-review`, `research`, `prototype` (callable originals in `~/.agents/skills`).
- `cloz-usage-now` reads Anthropic's undocumented usage endpoint; the gate falls back when it fails. `LIMIT` is calibrated from few data points; `cloz-usage-log report` collects more.
- `cloz-heartbeat` (pings silent workers) and the stale-decision sweep are tested with a mocked herdr only. Heartbeat runs while the orchestrator is open or from the optional per-project systemd timer (`deploy/cloz-heartbeat@.*`); with both off, silent workers go unnoticed.
- `herdr agent start` reports `agent_not_ready` while an agent boots; `cloz-spawn` tolerates it and waits for idle.

Next: read [docs/GUIDE.md](docs/GUIDE.md).
