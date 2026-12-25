# Cloz Crew

**Describe a feature once. One agent plans it and asks you what it needs; fresh, small agents build and review it.**

A single long agent session fills its context, forgets what you agreed, reviews its own work and interrupts you at random. Cloz Crew splits the job. An **orchestrator** is the only agent that talks to you: it turns your idea into a spec and tickets. Each ticket goes to a **worker**, a new agent in its own [herdr](#requirements) pane and git worktree, with one skill and one ticket. Scripts, not prompt promises, enforce the budget, the ticket format and the review before a merge.

| It fits if you | It does not fit if you |
|---|---|
| build features in a git repo and want to answer questions, not babysit agents | want a quick one-line fix: plain chat is faster |
| work on Linux, in a terminal, with herdr | need macOS or Windows, or an IDE plugin |
| use Claude models and can pay for several agents per feature | need a hard sandbox around what agents run ([limits](#known-limits)) |

[Example](#one-complete-example) · [Install](#requirements) · [How it works](#how-it-works) · [Limits](#known-limits) · [Docs](docs/README.md)

## One complete example

The formats below are the real ones; **the feature, names and numbers are invented**.

**You type**, in `clozpi` inside herdr, in your project:

```text
/skill:cloz-orchestrate add dark mode to the settings page
```

**You are asked** the open questions in one form (for example: follow the system theme, or only a manual switch?). Then the spec is printed and you approve it or ask for changes. Then the ticket breakdown, same way:

```text
1. **Theme setting is saved** / Blocked by: None / What it delivers: the choice survives a reload
2. **Settings page in dark** / Blocked by: 01 / What it delivers: a switch that changes the page
```

**You see** workers start in herdr panes (`01-theme-setting <pane>`), each writing a short report when it stops:

```text
STATUS: DONE
CHANGED: src/theme.ts, tests/theme.test.ts
CHECKS: npm test → 41 passed
```

A second agent reviews the change before it is merged into `feat/<feature>`. At any time, `cloz-status` prints where you stand (its output is in Spanish):

```text
Estado: 1/2 listos · 1 en curso (02)
Siguiente: esperar 02
```

(`1/2 done · 1 running (02)` / `next: wait for 02`.) If a worker hits a question the ticket does not answer, you get another form with the options and a recommended one.

**You get** a feature branch with reviewed commits and a final report of 10 lines or fewer. Merging it into your main line is up to you.

## Requirements

- Linux with `git`, `node` 22.18 or newer, `npm`, `jq`, `curl`, `python3`.
- [herdr](https://herdr.dev), the terminal multiplexer the agents run in.
- A Claude login in pi. The shipped profiles use Claude models.
- Skills that are not in this repo, in `~/.agents/skills`; a worker does not start if one of its skills is missing. The install downloads the missing ones at the commits in `config/skills.lock` and never overwrites a copy you have. The shipped profiles use:
  - from [mattpocock/skills](https://github.com/mattpocock/skills): `grilling`, `domain-modeling`, `tdd`, `code-review`, `research`, `prototype`, `diagnosing-bugs`, `writing-for-agents`, `resolving-merge-conflicts`
  - from gentleman-programming: `work-unit-commits` (only for git cleanup)
  - `ponytail` comes with the install
- Optional: user systemd (local decision model, heartbeat timer, memory cap per worker).

## Install

```bash
git clone https://github.com/CLozano03/cloz-crew.git ~/cloz-crew
~/cloz-crew/install.sh --check   # only checks the basic tools
~/cloz-crew/install.sh
```

It changes your home directory: links skills and `cloz-*` commands, adds allow rules and directories to `~/.claude/settings.json`, installs the pi harness `clozpi`, downloads the missing third-party skills, creates `~/.config/cloz/budget.conf` if missing, and downloads a local decision model (about 650 MB; skip with `CLOZ_SKIP_JEVOS=1`). Check the result with `cloz-doctor`.

Then open herdr, go to a git repo, start `clozpi`, log in once (`/login`) and type your idea as in the example. The `/skill:<name>` form is for `clozpi` (and pi); in Claude Code the same skill is `/<name>`, for example `/cloz-orchestrate`. To practise first without real agents, run `/skill:cloz-tutorial` or read the [tutorial](docs/TUTORIAL.md) (Spanish).

## How it works

Each ticket runs through one [LangGraph](https://langchain-ai.github.io/langgraphjs/) graph, saved on disk. Simplified:

```mermaid
flowchart TD
  T[Ticket you approved] --> W[Worker builds it<br/>own worktree]
  W --> C{Report passes<br/>the checks?}
  C -->|no| H([You decide])
  C -->|yes| R{Review}
  R -->|DONE| M[Merge into feat/feature]
  R -->|FAIL, first time| X[One automatic fix]
  X --> R
  R -->|blocked, second FAIL,<br/>merge conflict| H
```

A ticket or profile can skip the review. The full graph is in the [guide](docs/GUIDE.md#what-happens-to-a-report-cloz-finish).

Around it: spawns that would exceed your plan usage or spawn quotas wait in a queue; each role (implement, review, explore...) has a profile with its own model, tools and skills.

## What it asks you, and what it never decides alone

It asks you, in forms:

- the open design questions, before anything is built;
- approval of the spec and of the tickets;
- what a blocked worker cannot answer from its ticket;
- what to do with work that failed review or cannot be merged;
- approval of a plan before git cleanup commits, pushes or deletes branches;
- confirmation before the orchestrator runs a destructive command. Workers are refused instead.

It does not:

- approve a spec or tickets for you;
- answer an urgent (`now`, `today`) decision when you stay silent;
- merge work whose review did not pass;
- merge the feature branch into your main line.

One exception to know: a low-urgency (`whenever`) decision that states a default takes that default when it expires (72 hours unless set otherwise).

## Known limits

| Limit | What it means for you | What to do |
|---|---|---|
| Live plan usage comes from an undocumented Anthropic endpoint | It can change or stop working. The budget gate then uses the last figure clozpi saved, if it is recent | Check `cloz-budget`; your plan page is the truth |
| The destructive-command guard matches patterns; it is not a sandbox | Obfuscated commands get through, and so does a single plain `rm -rf` of anything inside the worktree, `.git` included | Do not run it on work you have not committed or cannot restore; use a container or VM if you need isolation |
| The same guard can be too strict | It may refuse a harmless search that only quotes a denied command | Reword the command |
| A process killed between sending a message and noting it | The send can happen twice (for example a duplicate Jira comment) | Ignore or delete the duplicate |
| Nobody watches silent workers with no orchestrator open and the timer off | A stuck worker goes unnoticed | `cloz-heartbeat on` in the project |
| The heartbeat timer does not inherit `CLOZ_HOME` or other `CLOZ_*` from your shell | With a custom `CLOZ_HOME` it watches the default directory | Keep the default, or after `cloz-heartbeat on` run `systemctl --user edit cloz-heartbeat@.service` and add `[Service]` and `Environment=CLOZ_HOME=/your/dir`. That drop-in survives the next `on`, which overwrites the unit itself |

## Links

- [Guide](docs/GUIDE.md): from zero to a finished feature
- [Reference](docs/REFERENCE.md): commands, [skills](docs/REFERENCE.md#skills), folders, file formats, errors
- [clozpi](pi/README.md): the harness the agents run on
- [Docker and servers](docs/DOCKER.md): run it in a container or over SSH
- [All documentation](docs/README.md)
