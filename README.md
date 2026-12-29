<div align="center">

# Cloz Crew

**Describe a feature once. A crew of small, focused agents builds it, and only bothers you when your judgment matters.**

![Node](https://img.shields.io/badge/node-%E2%89%A5%2022.18-339933?logo=nodedotjs&logoColor=white)
![Runs on herdr](https://img.shields.io/badge/runs%20on-herdr-5A67D8)
![Harness](https://img.shields.io/badge/harness-clozpi-8A2BE2)

[Quickstart](#quickstart) · [How it works](#how-it-works) · [Features](#what-makes-it-different) · [Docs](docs/README.md)

</div>

---

Autonomous multi-agent development with herdr. One **orchestrator** talks to you and hands each ticket to a **worker**.

| | |
|---|---|
| 🎯 **One conversation** | Your decisions arrive as one batched form. |
| 🧩 **Small contexts** | Each worker gets one skill and one ticket. |
| 📝 **Short reports** | Workers report in 15 lines or fewer. |
| 🚦 **Guard rails in code** | Scripts enforce limits, not prompt promises. |

## Quickstart

New here? Read the [tutorial](docs/TUTORIAL.md) (Spanish) or run `/skill:cloz-tutorial`.

**You need** Linux, `git`, `node` 22.18+, `npm`, `jq`, `curl`, `python3`, [herdr](https://herdr.dev) and a Claude login.

1. Install ([what it changes](docs/REFERENCE.md#install)):

   ```bash
   git clone https://github.com/CLozano03/cloz-crew.git ~/cloz-crew && ~/cloz-crew/install.sh
   ```

2. Inside herdr, in your git repo, start `clozpi` and `/login` once.
3. Type your idea: `/skill:cloz-orchestrate add dark mode to the settings page`.
4. Answer the form, approve the spec and tickets, then merge `feat/<feature>` yourself.

Container or SSH server? See [docs/DOCKER.md](docs/DOCKER.md).

## How it works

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

A saved [LangGraph](https://langchain-ai.github.io/langgraphjs/) graph takes each report through check, review and merge ([guide](docs/GUIDE.md#what-happens-to-a-report-cloz-finish)).

## What makes it different

- **Budget gate, spawn quotas, queue:** blocked spawns wait instead of overspending.
- **Profiles:** each role gets its own model, tools and skills, so workers start small.
- **One decision inbox:** `cloz-decide` sorts by urgency and never decides `now`/`today` alone.
- **Review before merge:** a failed review gets one automatic fix.
- **Research, not only code:** a `research` worker searches the web and a second one opens its sources ([guide](docs/GUIDE.md#research-profile-web-research-work-that-is-not-code)).
- **It asks before what matters:** nothing reaches your main line without you.
- **[clozpi](pi/README.md):** a guarded harness.

## Which doc do I read?

| I want to... | Read |
|---|---|
| Browse everything | [docs/README.md](docs/README.md) |
| Run a feature end to end | [docs/GUIDE.md](docs/GUIDE.md) |
| Research something, with sources | [docs/GUIDE.md](docs/GUIDE.md#research-profile-web-research-work-that-is-not-code) |
| Look up a command or error | [docs/REFERENCE.md](docs/REFERENCE.md) |
| Know the orchestrator's rules | [skills/cloz-orchestrate/SKILL.md](skills/cloz-orchestrate/SKILL.md) |
| Be taught | [docs/TUTORIAL.md](docs/TUTORIAL.md) (Spanish) |
| Use or change **clozpi** | [pi/README.md](pi/README.md) |
| Update code copied from gentle-pi | [pi/VENDORED.md](pi/VENDORED.md) |
| Use Docker or a server | [docs/DOCKER.md](docs/DOCKER.md) |
| See what is planned | [docs/ROADMAP.md](docs/ROADMAP.md) |

## Skills

<details>
<summary>Show the skills</summary>

| Skill | Purpose |
|---|---|
| `cloz-orchestrate` | Runs the loop. |
| `cloz-plan` | Turns an idea into approved tickets. |
| `cloz-worker-report` | Formats worker reports. |
| `cloz-tidy` | Cleans git after your approval. |
| `cloz-source-review` | Fact-checks research by opening its sources. |
| `cloz-dream` | Proposes a memory patch. |
| `cloz-grill-to-learn` | Teaches while it interviews you. |
| `cloz-tutorial` | Tours Cloz Crew. |

Trimmed copies of Matt Pocock's skills and outside skills: [reference](docs/REFERENCE.md#skills).

</details>

## Commands

<details>
<summary>Show the daily commands</summary>

| Command | Does |
|---|---|
| `clozpi` | Starts the harness. |
| `cloz-start` | Briefs you after a reboot. |
| `cloz-status` | Summarizes a feature. |
| `cloz-decide` | Lists and answers your decisions. |
| `cloz-panel` | Opens the web dashboard. |
| `cloz-budget` | Shows usage against your limits. |
| `cloz-heartbeat` | Watches silent workers. |
| `cloz-doctor` | Checks the install. |

All commands, flags and exit codes: [reference](docs/REFERENCE.md#commands).

</details>

## Repository layout

<details>
<summary>Show the folders</summary>

| Path | What |
|---|---|
| `scripts/` | The `cloz-*` commands |
| `tests/` | Shell tests |
| `dashboard/` | Web dashboard |
| `skills/` | Cloz skills |
| `profiles/` | Worker profiles |
| `config/` | Default settings |
| `deploy/` | systemd timers |
| `rules/` | Secret patterns |
| `bench/` | Benchmarks |
| `docs/` | Documentation |
| `pi/` | **clozpi** |

More detail: [reference](docs/REFERENCE.md#repository-layout).

</details>

## Known limits

| Limit | What it means for you | What to do |
|---|---|---|
| Plan usage comes from an undocumented Anthropic endpoint | It can break, leaving the gate on clozpi's last recent figure. | Trust your plan page over `cloz-budget`. |
| The destructive-command guard is not a sandbox | Obfuscated or [some plain deletes](docs/GUIDE.md#9-prompts-and-guards) get through. | Commit first, or use a container or VM. |
| The same guard can be too strict | It may refuse a search that quotes a denied command. | Reword the command. |
| A process killed between sending and noting a message | The message may be sent twice. | Delete the duplicate. |
| No orchestrator open and timer off | A stuck worker goes unnoticed. | Run `cloz-heartbeat on` in the project. |
| The heartbeat timer ignores your shell's `CLOZ_*` | A custom `CLOZ_HOME` is not watched. | [Add a drop-in](docs/GUIDE.md#cloz-heartbeat-silent-workers). |

Next: read [docs/GUIDE.md](docs/GUIDE.md).
