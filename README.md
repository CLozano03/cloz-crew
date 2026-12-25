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
| 🚦 **Guard rails in code** | Budget, spawn quotas, ticket gate and review before a merge are scripts, not prompt promises. |

## Quickstart

New here? Read [docs/TUTORIAL.md](docs/TUTORIAL.md) first (Spanish, with a safe sandbox practice), or run `/skill:cloz-tutorial` and the agent teaches you step by step.

**You need** Linux with `git`, `node` 22.18 or newer, `npm`, `jq`, `curl` and `python3`; [herdr](https://herdr.dev), the terminal multiplexer the agents run in; and a Claude login (the shipped profiles use Claude models). User systemd is optional: local decision model, heartbeat timer, memory cap per worker.

1. Install:

   ```bash
   git clone https://github.com/CLozano03/cloz-crew.git ~/cloz-crew
   ~/cloz-crew/install.sh --check   # only checks the basic tools
   ~/cloz-crew/install.sh
   ```

   It changes your home directory: links skills and `cloz-*` commands, adds allow rules and directories to `~/.claude/settings.json`, installs the pi harness `clozpi`, downloads the missing third-party skills (at the commits in `config/skills.lock`), creates `~/.config/cloz/budget.conf` if missing, and sets up the local decision model `jevos` as a systemd user service (about 650 MB once; skipped without user systemd or with `CLOZ_SKIP_JEVOS=1`). Check the result with `cloz-doctor`.
2. Open a terminal **inside herdr**, in the git repo you want to work on, start `clozpi` and log in once (`/login`).
3. Type your idea. It is `/skill:<name>` in `clozpi` (and pi); in Claude Code the same skill is `/<name>`, for example `/cloz-orchestrate`.

   ```text
   /skill:cloz-orchestrate add dark mode to the settings page
   ```

4. Answer the form (it batches the open questions), then approve the spec and the tickets.
5. Read the final report (10 lines or fewer). You get reviewed commits on `feat/<feature>`; merging it into your main line is up to you. Workers ran in the project's own herdr workspace (label = project dir name, created if missing), tabs `worker-<profile>`.

Prefer a container, or a server over SSH? See [docs/DOCKER.md](docs/DOCKER.md).

## How it works

```mermaid
flowchart LR
  H([You]) <-->|one batched form| O[Orchestrator<br/>cloz-orchestrate]
  O -->|cloz-spawn profile skill id ticket| G{budget + quota gate}
  G -->|ok| W[Workers<br/>worker-<profile> tabs]
  G -.->|blocked| Q[(queue)]
  W -->|inbox/id.md, 15 lines max| O
  W -->|cloz-decide new| D[(decisions inbox)]
  D -->|cloz-decide list| O
  O -->|cloz-decide answer| W
  W -->|report| F[cloz-finish<br/>LangGraph graph]
  F -->|reviewed work| M[(feat/feature)]
  R[(profiles)] --> O
```

### A ticket, start to finish

```mermaid
sequenceDiagram
  actor You
  participant O as Orchestrator
  participant W as Worker
  participant R as Reviewer
  You->>O: /skill:cloz-orchestrate "add X"
  O->>You: one form with every open question
  You->>O: answers
  O->>You: spec, then tickets
  You->>O: approval of each
  O->>W: one skill + one ticket
  W->>O: report (15 lines max)
  O->>R: review the change
  R->>O: pass, or one automatic fix
  Note over O,R: a pass merges into feat/feature
  O->>You: final report (10 lines max)
```

Each report goes through one [LangGraph](https://langchain-ai.github.io/langgraphjs/) graph per ticket, saved on disk, run by `cloz-finish`. It checks the report, has the change reviewed and merges it, launches one automatic fix after a first review FAIL, and asks you when it cannot go on (review blocked or failed again, merge conflict). A ticket or profile can skip the review. The full graph is in the [guide](docs/GUIDE.md#what-happens-to-a-report-cloz-finish).

## What makes it different

- **Budget gate, spawn quotas, queue.** `cloz-spawn` checks weighted token use and plan window % (`cloz-budget`), then spawn limits (`cloz-quota`), both set in `~/.config/cloz/budget.conf`. Blocked spawns wait in `cloz-queue`; an open orchestrator launches them in order (by hand: `cloz-spawn --drain`).
- **Profiles.** `explore`, `implement`, `review`, `verify` fix model, tools, context and preloaded skills per role (`implement` = `cloz-implement` + `tdd` + `ponytail`), so workers start small. `docs`, `security` and `migrate` cover documentation, read-only security review and cheap mechanical changes. Workers are named `<profile>-<id>` in herdr. `tidy` cleans git state (WIP, push, merged branches) in two phases and asks approval before changing anything.
- **One decision inbox.** `cloz-decide` has urgency, expiry, `--supersedes` and `sweep`: an expired low-urgency (`whenever`, 72 hours unless set otherwise) item takes its default if it states one; other expired items become STALE and, 3 days after they were created, are archived as `unanswered` (text kept; one with a default stays). Never decides `now`/`today` by itself.
- **Review before merge, one automatic fix.** A finished ticket gets a review worker and is merged into its feature branch only when the review approves it. Turn off with `CLOZ_AUTO_REVIEW=0` / `CLOZ_AUTO_FIX=0`.
- **LangGraph keeps the state.** Each ticket's review and merge is a [saved graph](docs/GUIDE.md#what-happens-to-a-report-cloz-finish), so a killed process or a restart does not lose where it was.
- **It asks before what matters.** Spec and tickets need your approval, git cleanup needs your approval of its plan, the orchestrator confirms destructive commands (workers are refused instead), and the feature branch is never merged into your main line for you.
- **Silent workers are noticed.** `cloz-heartbeat` pings them and then files a decision. It runs while the orchestrator is open; `cloz-heartbeat on` adds a timer for when it is closed, `off` removes it.
- **clozpi.** The pi harness workers run on: Vim prompt (via @jadelclemens/pi-vim), topbar, usage panel, destructive-command guard.
- **Local decision model.** `jevos` (`cloz-jevos`) answers yes/no probabilities on CPU at `127.0.0.1:8017`. No provider, no API key.

## Which doc do I read?

| I want to... | Read |
|---|---|
| Browse all documentation | [docs/README.md](docs/README.md) |
| Understand the idea and run a feature end to end | [docs/GUIDE.md](docs/GUIDE.md) |
| Look up a command, file format or error | [docs/REFERENCE.md](docs/REFERENCE.md) |
| Know what an agent must do when operating the flow | [skills/cloz-orchestrate/SKILL.md](skills/cloz-orchestrate/SKILL.md) |
| Be taught interactively | `/skill:cloz-tutorial` or [docs/TUTORIAL.md](docs/TUTORIAL.md) (Spanish) |
| Use or change **clozpi** | [pi/README.md](pi/README.md) |
| See what is copied from gentle-pi and how to update it | [pi/VENDORED.md](pi/VENDORED.md) |
| Understand the local decision model | [docs/DECISION-MODEL.md](docs/DECISION-MODEL.md) |
| Run it in Docker or on a server | [docs/DOCKER.md](docs/DOCKER.md) |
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
| `cloz-dream` | dream worker | Memory consolidation: proposes one patch, applies nothing |
| `cloz-spec`, `cloz-tickets`, `cloz-implement`, `cloz-handoff`, `cloz-triage`, `cloz-wayfinder` | you / flow | Trimmed copies of Matt Pocock's human-only skills (originals hashed in `skills/UPSTREAM.sha`) |
| `cloz-grill-to-learn` | you + agent | Default design interview: it teaches, you reason through 1-2 key decisions, then it recommends |
| `cloz-tutorial` | you + agent | Interactive tour of Cloz Crew |

The flow also uses skills from outside this repo, which the install downloads: see the [reference](docs/REFERENCE.md#skills).

</details>

## Commands

<details>
<summary>Show every <code>cloz-*</code> command</summary>

| Command | Does |
|---|---|
| `cloz-spawn <profile> <skill> <id> <ticket>` | Start a worker in its own pane, behind the ticket, budget and quota gates |
| `cloz-await <id>...` | Wait for reports and handle them (clozpi pushes them instead) |
| `cloz-finish <id>` | Handle a report: check, review, merge |
| `cloz-send <agent> <msg>` | Agent-to-agent message; see [docs/STEERING.md](docs/STEERING.md) |
| `cloz-progress <id> <state> "<line>"` | Worker progress log, shown by `cloz-status` |
| `cloz-wt` | One git worktree and branch per worker, merged into `feat/<feature>` |
| `cloz-queue` | Spawns that a gate blocked, oldest first |
| `cloz-profiles` | Worker profiles (also `/profiles` in clozpi) |
| `cloz-serve` | Long-lived servers in their own pane |
| `cloz-heartbeat` | Pings silent workers; `on`/`off` for the background timer |
| `cloz-ticket-check` | Gate: tickets must be valid and approved |
| `cloz-phase` | Records your approval of a spec or tickets |
| `cloz-policy-check <id>` | Blocks a diff that adds a credential |
| `cloz-budget` | Weighted token usage and plan % against the limits |
| `cloz-budget-watch` | Internal: budget check while workers run |
| `cloz-quota` | Spawn limits: per hour, per day, concurrent |
| `cloz-usage-now` | Live plan usage (5h / 7d) |
| `cloz-usage-log` | Dataset of what each worker costs |
| `cloz-decide` | Global inbox of human decisions |
| `cloz-status` | 3-line summary of a feature |
| `cloz-start` | Briefing after a reboot |
| `cloz-dashboard` | Web dashboard on 127.0.0.1:8780 |
| `cloz-panel` | Same as `cloz-dashboard` |
| `cloz-web` | Read-only board, also usable in Docker |
| `cloz-agent-state` | Internal: the state of each worker |
| `cloz-emit` | Internal: one line in the dashboard event log |
| `cloz-doctor` | Health check of the install and the gates |
| `cloz-tidy-check` | Suggests whether a repo needs the `tidy` profile |
| `cloz-jira` | Optional Jira mirror of the tickets |
| `cloz-jevos` | Local decision model |
| `cloz-dream` | Memory consolidation; see [docs/DREAMING.md](docs/DREAMING.md) |
| `cloz-pref` | Saves a human preference |
| `cloz-export` | Packs your state to move to another machine |
| `cloz-import` | Unpacks it there |
| `cloz-tutorial` | Sandbox behind `/skill:cloz-tutorial` |
| `cloz-startup-bench` | Times a worker's startup per extension |
| `cloz-claude-dirs` | Directories Claude Code may touch without asking |
| `cloz-place` | Internal: the pane for a new worker |
| `clozpi` | The pi harness |

Exact flags and exit codes: [docs/REFERENCE.md](docs/REFERENCE.md#commands).

Profiles live in `profiles/*.conf`; yours in `~/.config/cloz/profiles/` win on same name. Workers run as clozpi (`KIND=pi`); `KIND=claude` is still supported.

</details>

## Repository layout

<details>
<summary>Show the folders</summary>

| Path | What |
|---|---|
| `scripts/` | The `cloz-*` commands, installed as `~/.local/bin/cloz-<name>` (`lib.sh` is internal). `spawn`, `finish`, `queue`, `decide`, `status` and `budget` are TypeScript in `scripts/lib/*.mts`, run by Node without a build; the `.sh` files only launch them |
| `tests/` | Shell tests. `tests/run.sh` runs them in parallel; `--all` adds the slow worker-launch test, which otherwise runs only when launching changed. clozpi tests: `pi/scripts/test.sh` |
| `dashboard/` | The web dashboard behind `cloz-panel` |
| `skills/` | The cloz skills (orchestrate, plan, worker-report, tidy, dream, tutorial, grill-to-learn) and trimmed copies of Matt's human-only ones |
| `profiles/` | Worker profiles: `explore`, `implement`, `review`, `verify`, `tidy`, `triage`, `docs`, `security`, `migrate` |
| `config/` | Allow rules, extra directories, default `budget.conf`, third-party skill versions and the `jevos` service unit |
| `deploy/` | systemd units of the heartbeat and dream timers |
| `rules/` | Secret patterns for `cloz-policy-check` |
| `bench/` | Benchmarks |
| `Dockerfile` | The image of [docs/DOCKER.md](docs/DOCKER.md) |
| `docs/` | Guide, decision model, roadmap, research |
| `pi/` | **clozpi**, the pi harness; see [pi/README.md](pi/README.md) |

</details>

## Known limits

| Limit | What it means for you | What to do |
|---|---|---|
| Live plan usage comes from an undocumented Anthropic endpoint | It can change or stop working. The budget gate then uses the last figure clozpi saved, if it is recent | Check `cloz-budget`; your plan page is the truth |
| The destructive-command guard matches patterns; it is not a sandbox | Obfuscated commands get through, and so does a single plain `rm -rf` of anything inside the worktree, `.git` included | Do not run it on work you have not committed or cannot restore; use a container or VM if you need isolation |
| The same guard can be too strict | It may refuse a harmless search that only quotes a denied command | Reword the command |
| A process killed between sending a message and noting it | The send can happen twice (for example a duplicate Jira comment) | Ignore or delete the duplicate |
| Nobody watches silent workers with no orchestrator open and the timer off | A stuck worker goes unnoticed | `cloz-heartbeat on` in the project |
| The heartbeat timer does not inherit `CLOZ_HOME` or other `CLOZ_*` from your shell | With a custom `CLOZ_HOME` it watches the default directory | Keep the default, or after `cloz-heartbeat on` run `systemctl --user edit cloz-heartbeat@.service` and add `[Service]` and `Environment=CLOZ_HOME=/your/dir`. That drop-in survives the next `on`, which overwrites the unit itself |

Next: read [docs/GUIDE.md](docs/GUIDE.md).
