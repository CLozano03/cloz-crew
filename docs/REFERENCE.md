# Cloz flow reference

Walkthrough and concepts: [docs/GUIDE.md](GUIDE.md). This file is the precise reference.

## Install
`~/cloz-crew/install.sh --check` only checks the basic tools; `install.sh` changes your home directory:

- links the skills, and the `cloz-*` commands into `~/.local/bin`;
- adds allow rules and directories to `~/.claude/settings.json`;
- installs the pi harness `clozpi` (the shipped profiles use Claude models);
- downloads the missing third-party skills at the commits in `config/skills.lock`;
- creates `~/.config/cloz/budget.conf` if missing;

Check the result with `cloz-doctor`. User systemd is optional: it gives the heartbeat timer and the memory cap per worker. Skills are `/skill:<name>` in clozpi and pi, `/<name>` in Claude Code.

## State and files
- Per-project dir (outside repos): `${CLOZ_HOME:-~/.local/state/cloz}/<project>-<hash>/`, exported as `$CLOZ_DIR` in scripts and given to every worker as an absolute path. Contains `inbox/<id>.md` (worker reports).
- Global decisions: `${CLOZ_HOME:-~/.local/state/cloz}/decisions/<id>.md` (open) and `decisions/done/<id>.md` (answered).
- Budget config: `~/.config/cloz/budget.conf`. Profiles: `~/cloz-crew/profiles/*.conf`, overridden by `~/.config/cloz/profiles/` (`cloz-profiles list`, `/profiles` in clozpi).
- `/corte` notice: when a ticket is reported DONE and merged with the orchestrator's context at or above the threshold, the report message gains one line with the token count, telling it to suggest `/corte`. Default 80000 tokens; `ROTATE_AT=<n>` in `budget.conf`, overridden by env `CLOZ_ROTATE_AT`; 0 = off. Never on review, FAIL or BLOCKED reports, nor when usage is unknown.
Profile key `AUTO_REVIEW` (default 1): `0` means a DONE of that profile launches no auto-review worker (tidy, explore, docs, review set 0). `REVIEW="<profile> <skill>"` (default `review code-review`) picks who reviews it.
A ticket line `**Review:** no (reason)` does the same for that ticket (read at launch, so an edit made later does not count; never for a fix, work a review was already briefed on, or a report with a `RISK:` line, which the review is told to check first); without a reason `ticket-check` rejects it.

Alerts when cloz needs you (off by default; `scripts/lib/alert.sh`): a new decision and every `NOTIFY HUMAN` notice about a worker or `cloz-tidy-check` send one alert. QUEUED sends none, nor does the reprint of pending decisions.
- `CLOZ_PUSH_URL`: ntfy-style URL, POSTed to with `curl`.
- `CLOZ_PUSH_DESKTOP=1`: `herdr notification show`, used when no URL is set.

Sent: the title (a decision's own title, or the notice's), plus the body `needs you` or `decision <id>`. Never context, ticket, report or option text. A failed alert is silent; a hung one is killed after 3 s.

Auto-fix: when an auto-review reports FAIL, `finish.sh` writes a fix ticket (`NN-fix-*.md`, same feature) and launches it once with the original worker's profile and skill; the ticket also asks for the root cause of each finding, a search for other places with the same cause, fixes for those inside the original scope, and a report of what was searched and left; for unmerged work in review the fix's worktree is cut from that work (see GATES.md). The human gets the decision instead if the fix's review fails, the review is BLOCKED (or blocked by policy), the work is held after a non-passing report, the original ticket or its profile/skill is not found, or the launch is refused (queued is not refused) or was interrupted (the fix may be running: check first). `CLOZ_AUTO_FIX=0` turns it off.

Report format (worker writes, 15 lines or fewer):
```
STATUS: DONE|FAIL|BLOCKED
CHANGED: <paths>
CHECKS: <command → result>   (EVIDENCE: or COMMIT: also accepted as proof; `finish.sh`)
NOTES: <only what the orchestrator must know; decision id if BLOCKED>
NEXT: <optional: the next ticket in scope>
```

## cloz-web

Read-only board of inbox and waits. `cloz-web` (`scripts/web.sh`, port `CLOZ_WEB_PORT`, default 8787, GET only, no auth; listens on 127.0.0.1, or on `CLOZ_WEB_HOST`: set another host only behind a loopback-only publish, as the [Docker image](DOCKER.md) does) serves a page plus `/state.json` over every project under `$CLOZ_HOME` that has an `inbox/`. Per project: `agents` (id, state, intent, last), `inbox` (open decisions of the project or unscoped, and pending messages to `human`), `waits` (`{from,to}` per pending message in `messages.jsonl`) and `nodes` (the graph: agents with a live pane plus anyone on a wait edge; idle, reviewed or dead agents are left out). A failing project returns `error`. Refreshes every 5 s.
The six states: `trabajando`, `esperando-humano`, `esperando-agente`, `bloqueado`, `listo-para-revisar`, `muerto` (one derivation, `scripts/lib/agent-state.sh`, shared with `cloz-status`).

## Commands
Every `scripts/<name>.sh` is installed as `cloz-<name>`. "Exit" lists the codes that mean something; any other non-zero is an unexpected error. The TypeScript commands (`spawn`, `finish`, `queue`, `decide`, `status`, `budget`) need Node 22.18+ (exit 1 otherwise).

### Workers
| Command | Does |
|---|---|
| `cloz-spawn [--force] [--workspace <label>] <profile> <skill> <id> <ticket>` | Launches a worker in a herdr pane: ticket gate, blockers DONE (not for `tidy`/`explore`; `tidy` needs no ticket), budget and quota gates, pane, `herdr agent start`, `/skill` prompt. `--force` skips budget and quota; `--drain` / `--queue` are `cloz-queue drain` / `list`. Env: `CLOZ_AGENT_ARGS` (extra CLI args), `CLOZ_WORKSPACE`, `CLOZ_WORKER_MEM` (8G), `CLOZ_READY_TIMEOUT` (30 s), `CLOZ_NO_WT=1` (no worktree), `CLOZ_ALL_SKILLS=1`, `CLOZ_ANY_TICKET=1`. Exit: 0 launched, 1 not in herdr / bad profile or skill / never started, 2 usage, 4 blocked and **queued**, 3 budget or 5 quota only while draining, 6 ticket gate |
| `cloz-await [--force] <id>...` | Polls `inbox/<id>.md` (`CLOZ_TIMEOUT` 900 s), runs `cloz-finish`, reports BLOCKED / gone / timeout / QUEUED (still exit 0). Re-checks the budget every `CLOZ_USAGE_EVERY` s (150): over it, warns and files one urgent decision, never kills. Refuses (exit 0) where reports are pushed (`CLOZ_PUSH=1`, clozpi) unless `--force` |
| `cloz-finish <id>` | Handles a written report; see [cloz-finish](#cloz-finish-and-the-graph) |
| `cloz-send [--now\|--after] <agent\|id> <msg>` | Message prefixed `[from <agent>]`: mailbox `$CLOZ_DIR/steer/<name>/` if the pi worker is live (`.alive` newer than `CLOZ_ALIVE_TTL`, 15 s), else `herdr agent prompt` (flags ignored, with a warning). `--now` interrupts, `--after` waits for the turn to end. Exit 2 usage. See [STEERING.md](STEERING.md) |
| `cloz-progress <id> EMPIEZO\|SIGO\|ESPERO\|TERMINADA "<line>"` | Appends to `$CLOZ_DIR/log/<id>.log`; the last line shows in `cloz-status`. Exit 2 usage |
| `cloz-wt new <feature> <id>` / `commit <id>` / `merge <id> [commit]` / `drop <id> [--force]` / `gc` / `list` | One worktree and branch `cloz/<feature>/<id>` per worker, merged into `feat/<feature>` (cut from `CLOZ_BASE_BRANCH`, else develop, origin/HEAD, main/master, current). `drop --force` discards unmerged work. One git step of a merge may take `CLOZ_MERGE_TIMEOUT` (300 s). Exit 1 not done, 2 usage, 8 merge conflict. See [GATES.md](GATES.md) |
| `cloz-session open <pid>` / `commit` / `up [n]` / `list` / `drop <n> [--force]` | Own copy for a second session you open: a worktree in `$CLOZ_DIR/copies/<n>/`, branch `session/<n>`, cut from the base branch (as `cloz-wt`), sharing state, `.scratch` and dependencies. `clozpi` calls `open`; its `session-copy` extension calls `commit` (only acts in a copy, on its `session/<n>` branch) and `list` (uncommitted work of every worktree, copies not pushed up). `up` merges the copy into the base branch: refused on a conflict, a file uncommitted or an untracked/ignored file in the way where it lands, or a copy off its branch; never pushes, stashes or forces. `up` also refuses when a commit that would enter the base adds a credential (`rules/secrets.rule`, same excused paths as `cloz-policy-check`) and names the file, not the value. `drop --force` discards work. See [GUIDE.md](GUIDE.md#a-second-session-in-the-same-repo) |
| `cloz-queue list` / `drain [--auto]` / `add <root> <profile> <skill> <id> <ticket> <reason>` | Spawns a gate blocked, oldest first; `drain` launches while the gates allow (`--auto`: only this orchestrator's). Older than 24 h or failing for another reason: stays and files one decision. An open orchestrator drains by itself. Exit 2 usage |
| `cloz-profiles [list]` / `show <name>` / `new <name> [from]` / `resolve <name>` | Worker profiles (`/profiles` in clozpi); `new` copies `from` (default `implement`). `resolve` is for scripts (exit 2 unknown, 3 invalid). Exit 1 error |
| `cloz-serve <name> <command>` / `list` / `stop <name>` | Long-lived server in its own pane (tab `servers`); the same name restarts it there. Records in `$CLOZ_DIR/servers/`. Needs herdr. Exit 1 error, 2 usage |
| `cloz-heartbeat [on\|off\|status]` | No argument: one pass over live workers. No signal for `CLOZ_SILENT_MIN` (20) min → ping, up to `CLOZ_PING_MAX` (2), then one `whenever` decision; never kills. `on`/`off`/`status`: this project's systemd user timer (main checkout). Exit 1 no user systemd, 2 usage. See [GUIDE.md](GUIDE.md#cloz-heartbeat-silent-workers) |

### Gates and budget
| Command | Does |
|---|---|
| `cloz-ticket-check [file\|dir\|feature]...` | No argument: current feature. Every ticket must be `.scratch/<feature>/issues/NN-*.md` with `Blocked by` (existing numbers, no cycle), a checkbox, `spec.md`, an approved `.approved` (neither for the one ticket of a [small path](GATES.md#small-path) feature), and a reason on any `**Review:** no`. `CLOZ_ANY_TICKET=1` skips. Exit 6 with reasons, 2 no feature |
| `cloz-phase approve spec\|tickets [feature]` / `show [feature]` | Records a `/skill:cloz-plan` approval in `.approved` (`approve` needs an answered form in clozpi; a typed question is not an answer). Exit 2 usage, 6 step out of order or no spec |
| `cloz-policy-check <id>` | Exit 7 if the worker's diff adds a credential (`rules/secrets.rule`) or cannot be checked; files outside the ticket `Scope:` only print a `note:` |
| `cloz-budget [--check]` | Weighted usage in the window (`~/.config/cloz/budget.conf`) plus plan %. `--check` exits 3 at `BLOCK_AT × LIMIT` (`LIMIT=0`: off), `BLOCK_PCT` (90, 5h) or `BLOCK_PCT_7D` (95) |
| `cloz-budget-watch` | Internal: one budget check while workers run; over it, one line and one decision; back under it, that decision is closed in every project |
| `cloz-quota [status]` / `check` / `record <id> <profile>` | Spawns vs `MAX_SPAWN_HOUR` (8), `MAX_SPAWN_DAY` (60), `MAX_CONCURRENT` (4). `check` exits 5; 2 usage |
| `cloz-usage-now [max_age_s]` | Live plan % (5h, 7d) as JSON from Anthropic's undocumented endpoint, cached 60 s; exit 1 if unknown (budget then uses clozpi's `usage.json`) |
| `cloz-usage-log snap` / `start <id> <profile> <skill> <kind>` / `record <id>` / `report [N]` / `score [days]` | What each worker costs (`start`/`record` are called by spawn/finish); `report` averages the last N (50) rows of `$CLOZ_HOME/usage.jsonl`; `score` (30 days) gives, per project, the cost of each merged ticket that stayed: redone = git-reverted, or named by a later ticket's `**Redoes:** <feature>/<NN-name>` line |

### Decisions and views
| Command | Does |
|---|---|
| `cloz-decide new` | `--from`, `--title`; `--type decision` (default; ≥2 `--opt`), `approval` (needs `--preview FILE`; with fewer than 2 `--opt` they are approve/reject) or `info` (no `--opt` needed: `ack`). Optional `--urgency now\|today\|whenever` (today), `--expires HOURS` (now: none, today: 24, whenever: 72), `--ctx`, `--why`, `--example`, `--rec`, `--default`, `--worker`, `--project`, `--supersedes ID`. Prints the id. Exit 2 unknown flag, missing `--from`/`--title`, bad `--urgency`/`--type`, too few `--opt`, approval without `--preview` |
| `cloz-decide list [--all] [--no-sweep] [--project P]` | Sweeps, then open decisions of project P (default this repo, `all` = every one); `--all` adds the closed ones (answered, superseded, unanswered) |
| `cloz-decide pending [--json] [--project P]` | Open decisions as `ask_user_question` payloads; `--json`: batches of at most 4, stale ones grouped in one question |
| `cloz-decide show <id>` / `answer <id> <text>` | Whole file / record the answer, move to `decisions/done/`, message the worker if it is still running |
| `cloz-decide sweep` | Expired `whenever` with a default is answered with it; other expired or orphaned ones become STALE. A STALE one without a default is archived as `unanswered` 3 days after creation; with a default it stays open. Never decides `now`/`today` |
| `cloz-decide mark <id> act\|ignore` | Set the `escalation:` mark. Never closes |
| `cloz-status [feature\|dir] [--detail\|--json\|--changed]` | 3-line summary of a feature, with its cost (`--json`: `cost_usd`). Over `CLOZ_FEATURE_USD` (10, 0 = off) `cloz-finish` files one decision per feature; nothing is stopped. Exit 2 usage. See [GUIDE.md](GUIDE.md#cloz-status-the-summary-the-human-reads) |
| `cloz-start` | Briefing after a reboot: env, tickets, budget, queue, decisions, journal, agents, git, timers. Only renames the herdr tab |
| `cloz-web` | Read-only board, port `CLOZ_WEB_PORT` (8787); see [cloz-web](#cloz-web) |
| `cloz-agent-state <state-dir> [id...]` | Internal: the six agent states, one per line |
| `cloz-emit <type> [key=value...]` | Internal: one line in the event log (`CLOZ_EVENTS`, default `$CLOZ_HOME/events.jsonl`). Never fails |

### Setup, maintenance and helpers
| Command | Does |
|---|---|
| `cloz-doctor [--full]` | No model: deps, LangGraph, links, skills, upstream drift, gates on fixtures, guard tests; `--full` adds `tests/run.sh --all`. Exit 1 on FAIL (WARN passes) |
| `cloz-small start "<task>"` / `done` | Small path, inline: while open, the orchestrator edits code with no dialog, except a risky path (`risk.py`) or past 150 changed lines since `start` (`check <path>`, asked by the guard). Earlier changes are not counted or touched. One open per checkout; `done` prints the diff stat. Events `small.start`/`small.done`. Exit 1 refused or none open, 2 usage. Limits: [GATES.md](GATES.md#small-path) |
| `cloz-tidy-check [repo]` | One line: does this repo need `tidy`? Yes at 3+ merged or gone branches, or 10+ uncommitted files; on SUGGESTED prints a `NOTIFY HUMAN` payload. Never spawns, always exit 0 |
| `cloz-jira epic <feature> [summary]` / `sync <feature> <ticket>...` / `move <id> <state> [comment]` / `comment <id> <text>` / `sprint <id>` / `key <id>` | Best-effort mirror, only with `CLOZ_JIRA_PROJECT` set. Exit 0, 2 usage. See [GUIDE.md](GUIDE.md#jira-mirror) |
| `cloz-dream due` / `collect [days]` / `spawn [days]` / `run` / `approve <patch>` / `apply <patch>` / `memory` | Memory consolidation (7 days); `due` exits 0 if none in 12 h, `run` is for the timer (`DREAM_FORCE=1` skips the check), `approve` files the patch as a decision (`AGENTS_MAX` 40 lines). Exit 2 usage. See [DREAMING.md](DREAMING.md) |
| `cloz-pref "<preference> — <why>"` | Appends a dated line to `$CLOZ_DIR/prefs.md`. Exit 2 usage |
| `cloz-export [out.tar]` / `cloz-import <tar> [old-repo-path=new-repo-path ...]` | Move state, own profiles and clozpi settings between machines (no credentials). Default name `cloz-export-<date>.tar`. Run `install.sh` on the new machine first |
| `cloz-tutorial setup` / `run <cmd>` / `scenario <name>` / `progress [set N\|miss TAG\|reset]` / `clean` | Sandbox behind `/skill:cloz-tutorial`; never starts agents. Scenarios: `done NN`, `fail NN`, `decision`, `bad-ticket`, `fix-ticket`, `reset`. Env `CLOZ_TUTORIAL_DIR`, `CLOZ_TUTORIAL_PROGRESS`. Exit 1 no sandbox, 2 usage |
| `cloz-startup-bench <profile> [runs]` | Times a worker's startup (median of 3) per extension; writes `docs/startup-bench-<profile>-<date>.md`. Needs herdr; no model call |
| `cloz-claude-dirs [settings.json]` | Merges the directories Claude Code may touch without asking (`config/claude-dirs.json` + your `~/.config/cloz/claude-dirs.json` + repos in `$HOME`); run by install |
| `cloz-place <root> <profile> [workspace]` | Internal: the pane for a new worker (`CLOZ_MAX_PANES_PER_TAB` 4, `CLOZ_TAB`) |
| `clozpi` | The pi harness; see [pi/README.md](../pi/README.md) |

## cloz-finish and the graph
The one step after a report, shared by `cloz-await` and clozpi's `crew-inbox`: gates the report, merges it, keeps it for review or judges a review, prints it, mirrors to Jira, records usage, closes the pane. Each report runs through a LangGraph graph per repo + feature + ticket; how it works and how to recover is in [the guide](GUIDE.md#what-happens-to-a-report-cloz-finish). Idempotent per report version.

| Call | Does |
|---|---|
| `cloz-finish <id>` | Handle the report of `<id>` |
| `cloz-finish --orphans` / `--orphan <id>` | Handle unfinished reports and leftovers (every 5 min by the orchestrator) / relaunch the missing review of one |
| `cloz-finish --dead <id>` | The worker vanished without a report: prints the NOTIFY payload |
| `cloz-finish --accept <id> <commit> <report-version>` | Merge work the human accepted, if nothing newer exists |
| `cloz-finish --nolaunch <review-id> <exit>` / `--nofix <fix-id> <why>` | Used by the queue: a review or automatic fix will not run, so file the decision (exit 1: not filed) |
| `cloz-finish --closed <id> <feature>` | Used by `cloz-wt drop`: mark the ticket's thread closed |
| `cloz-finish --draw` | Print the graph (mermaid) |

Env: `CLOZ_AUTO_REVIEW=0`, `CLOZ_AUTO_FIX=0`, `CLOZ_FOCUS_GRACE` (10 s unfocused before a pane closes), `CLOZ_MERGE_TIMEOUT` (300 s), `CLOZ_ROTATE_AT`.

State, all in `$CLOZ_DIR`: `langgraph.db` (the threads), `review/` (DONE not merged yet), `done/` (handled report versions), `locks/`, `fixes/`, `lost/`, `sent/`, `oldwork/`, `engine-graph`.

| Error | Meaning / what to do |
|---|---|
| `LangGraph is not installed` | Run the `npm ci` command it prints (or `bootstrap.sh`); `cloz-doctor` checks it |
| `<ticket> cannot go on: ... nothing merged` | The saved thread does not fit the graph: answer the decision (`cloz-decide list`) |
| `the merge turn of feat/<f> is still locked` | Another merge or a hung git hook holds it; nothing merged, run again |
| `<id>: no report` / `no reviewed commit for <id>` | Nothing to handle / refusing to merge a branch blind |
| `stopped, nothing else is merged: ...` | Unexpected error; fix the cause and run `cloz-finish <id>` |

Exit: 0 handled (also when not merged: read the output), 1 error or usage, 128 not in a git repo.

Each worker pane runs in its own systemd scope capped at `CLOZ_WORKER_MEM` (default 8G): a runaway process is killed alone and `crew-inbox` tells the orchestrator. No user systemd = no cap.

`lib.sh` is internal (sourced by the scripts), not a command.

## Skills
| Skill | Who uses it | Purpose |
|---|---|---|
| `cloz-orchestrate` | orchestrator | The loop: decisions, tickets, spawn, await, route, close |
| `cloz-plan` | orchestrator | Idea to spec and valid tickets: grill, `cloz-spec`, `cloz-tickets`, check; text, form, `cloz-phase approve` per step |
| `cloz-worker-report` | every worker | Report format and how to ask for a human decision |
| `cloz-tidy` | `tidy` worker | Git cleanup in two phases, approval before changes |
| `cloz-dream` | dream worker | Memory consolidation: proposes one patch, applies nothing |
| `cloz-update-docs` | orchestrator, after the whole-spec review | Worker skill (`docs` profile): fixes the living docs a finished feature made false or left incomplete |
| `cloz-spec`, `cloz-tickets`, `cloz-implement`, `cloz-handoff`, `cloz-triage`, `cloz-wayfinder` | you / flow | Trimmed copies of Matt Pocock's human-only skills (originals hashed in `skills/UPSTREAM.sha`) |
| `cloz-grill-to-learn` | you + agent | Default design interview: it teaches, you reason through 1-2 key decisions, then it recommends |
| `cloz-tutorial` | you + agent | Interactive tour of Cloz Crew |

The flow and the shipped profiles also call skills from outside this repo, in `~/.agents/skills`: `grilling`, `domain-modeling`, `tdd`, `code-review`, `research`, `prototype`, `diagnosing-bugs`, `writing-for-agents`, `resolving-merge-conflicts`, `work-unit-commits`, and `ponytail` (a pi package). `install.sh` downloads the missing ones (not `ponytail`, which comes with the pi packages) at the commits in `config/skills.lock`.

## Repository layout
| Path | What |
|---|---|
| `scripts/` | The `cloz-*` commands (`lib.sh` is internal). TypeScript logic (`spawn`, `finish`, `queue`, `decide`, `status`, `budget`) in `scripts/lib/*.mts`, run by Node without a build, the `.sh` files only launch them; the graph in `scripts/lib/graph/` |
| `tests/` | Shell tests: `tests/run.sh` (parallel). Since `$CLOZ_TEST_BASE` (default develop), the slow worker-launch test runs only when launching changed and `finish-graph-*` only when something cloz-finish depends on changed; `--list` shows the choice. **`tests/run.sh --all` is required before merging a feature into develop.** clozpi tests: `pi/scripts/test.sh` |
| `skills/` | The skills above |
| `profiles/` | Worker profiles: `explore`, `research`, `implement`, `review`, `tidy`, `docs`, `migrate`; yours in `~/.config/cloz/profiles/` win on same name |
| `config/` | Allow rules, extra directories, default `budget.conf`, third-party skill versions |
| `deploy/` | systemd units of the heartbeat and dream timers |
| `rules/` | Patterns of the policy gate |
| `bench/` | Benchmarks |
| `Dockerfile` | The image of [DOCKER.md](DOCKER.md) |
| `docs/` | Guide, reference, research ([index](README.md)) |
| `pi/` | **clozpi**, the pi harness ([README](../pi/README.md)) |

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
  Note over W: pane closed once the BLOCKED report is handled
  O->>W: cloz-spawn again, ticket names decisions/done/id.md
```

## Worker status (what the orchestrator does)
```mermaid
stateDiagram-v2
  [*] --> Spawned: cloz-spawn
  Spawned --> Working: prompt sent
  Working --> Waiting: herdr blocked (dialog)
  Waiting --> Working: answered
  Working --> Done: inbox STATUS DONE
  Working --> Failed: inbox STATUS FAIL
  Working --> Blocked: inbox STATUS BLOCKED
  Done --> [*]: pane closed by cloz-finish
  Failed --> [*]: pane closed by cloz-finish
  Blocked --> [*]: pane closed by cloz-finish
  note right of Failed
    No cloz-send after a report:
    retry with a new cloz-spawn
  end note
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
| `cloz-decide`, `cloz-status` or `cloz-budget` complains about Node | They need Node 22.18 or newer; update the `node` on your PATH |
| `not inside herdr` | `HERDR_ENV` is not `1`; start your agent inside herdr |
| `BUDGET BLOCK` / `QUOTA BLOCK` | Units ≥ `BLOCK_AT × LIMIT`, plan % ≥ `BLOCK_PCT`/`BLOCK_PCT_7D`, or a spawn quota hit. `cloz-spawn` prints `QUEUED`, a `NOTIFY HUMAN` line with an `ask_user_question` payload, and exits 4; an open orchestrator launches it when the gate allows (or `cloz-spawn --drain`), `--force` overrides |
| `unknown profile <name>` | `cloz-profiles list`; create with `cloz-profiles new <name>` or `/profiles` |
| `agent_not_ready` on start | Agent still booting; `cloz-spawn` already tolerates it. If the pane shows a trust/login dialog, answer it once manually |
| `cloz-await`: "agent gone, no report" | Worker exited without reporting; `herdr agent list`, close its pane, re-spawn with the same id |
| `cloz-await`: BLOCKED | Worker waits on a dialog or a decision; `herdr agent read <id> --lines 30`, then `cloz-decide list` |
| `cloz-await`: timeout | Worker still running after `CLOZ_TIMEOUT`; raise it or inspect the pane |
| Worker says a skill doesn't exist | The prompt must begin with `/skill`; `disable-model-invocation` skills only resolve as slash commands |
| Worker can't write the report | claude needs `--add-dir $CLOZ_DIR` (added by `cloz-spawn`); pi (clozpi) has no such limit |
| Command not found | Run `~/cloz-crew/install.sh` |
| clozpi asks to confirm `rm`, or Claude Code asks for an "external directory" | `CLOZ_RM_SAFE` / `cloz-claude-dirs`: see `docs/GUIDE.md` §9 |
| Foreground `sleep` blocked by `guard` | Use `bg_run`; a worker without it runs the command directly or sleeps in steps of 20 s |

## Token rules
One skill and one ticket per worker; reports 15 lines or fewer; paths instead of content; scripts for anything mechanical; cheapest viable role.
