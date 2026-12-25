# Cloz flow reference

Walkthrough and concepts: [docs/GUIDE.md](GUIDE.md). This file is the precise reference.

## State and files
- Per-project dir (outside repos): `${CLOZ_HOME:-~/.local/state/cloz}/<project>-<hash>/`, exported as `$CLOZ_DIR` in scripts and given to every worker as an absolute path. Contains `inbox/<id>.md` (worker reports).
- Global decisions: `${CLOZ_HOME:-~/.local/state/cloz}/decisions/<id>.md` (open) and `decisions/done/<id>.md` (answered).
- Budget config: `~/.config/cloz/budget.conf`. Profiles: `~/cloz-crew/profiles/*.conf`, overridden by `~/.config/cloz/profiles/` (`cloz-profiles list`, `/profiles` in clozpi).
- `/corte` notice: when a ticket is reported DONE and merged with the orchestrator's context at or above the threshold, the report message gains one line with the token count, telling it to suggest `/corte`. Default 80000 tokens; `ROTATE_AT=<n>` in `budget.conf`, overridden by env `CLOZ_ROTATE_AT`; 0 = off. Never on review, FAIL or BLOCKED reports, nor when usage is unknown.
Profile key `AUTO_REVIEW` (default 1): `0` means a DONE of that profile launches no auto-review worker (tidy, explore, docs, triage, review, verify, security set 0).
A ticket line `**Review:** no (reason)` does the same for that ticket (read at launch, so an edit made later does not count; never for a fix, work a review was already briefed on, or a report with a `RISK:` line, which the review is told to check first); without a reason `ticket-check` rejects it.

Auto-fix (only for work with no worktree; unmerged work in review always gets a decision, see GATES.md): when an auto-review reports FAIL, `finish.sh` writes a fix ticket (`NN-fix-*.md`, same feature) and launches it once with the original worker's profile and skill. The human gets the decision instead if the fix's review fails, the review is BLOCKED, the original ticket is not found, or the launch is refused (queued is not refused) or was interrupted (the fix may be running: check first). `CLOZ_AUTO_FIX=0` turns it off.

Report format (worker writes, 15 lines or fewer):
```
STATUS: DONE|FAIL|BLOCKED
CHANGED: <paths>
CHECKS: <command → result>   (EVIDENCE: or COMMIT: also accepted as proof; `finish.sh`)
NOTES: <only what the orchestrator must know; decision id if BLOCKED>
NEXT: <optional: the next ticket in scope>
```

## cloz-web

Read-only board of inbox and waits; the full dashboard is `cloz-panel` (GUIDE.md §5). `cloz-web` (`scripts/web.sh`, port `CLOZ_WEB_PORT`, default 8787, 127.0.0.1, GET only) serves a page plus `/state.json` over every project under `$CLOZ_HOME` that has an `inbox/`. Per project: `agents` (id, state, intent, last), `inbox` (open decisions of the project or unscoped, and pending messages to `human`), `waits` (`{from,to}` per pending message in `messages.jsonl`) and `nodes` (the graph: agents with a live pane plus anyone on a wait edge; idle, reviewed or dead agents are left out). A failing project returns `error`. Refreshes every 5 s.
The six states: `trabajando`, `esperando-humano`, `esperando-agente`, `bloqueado`, `listo-para-revisar`, `muerto` (one derivation, `scripts/lib/agent-state.sh`, shared with `cloz-status`).

## Commands
| Command | Does |
|---|---|
| `cloz-spawn [--force] <profile> <skill> <id> <ticket>` | Gates: budget (exit 3) and spawn quotas (exit 5); if blocked the spawn is **queued (exit 4)**. Else → pane in workers tab → `herdr agent start` (kind/model/tools/skills from the profile) → waits idle → sends `/skill Read <ticket>…` |
| `cloz-startup-bench <profile> [runs]` | Times a worker's startup (pane → idle, median of 3) for the full profile, `-ne`, and without each `-e` package/extension; writes `docs/startup-bench-<profile>-<date>.md`. By hand, no model call |
| `cloz-serve <name> <command>` / `list` / `stop <name>` | Server in its own pane (tab `servers` of the project workspace), no focus; same name restarts it there. Records in `$CLOZ_DIR/servers/`, apart from workers |
| `cloz-spawn --drain` / `--queue` | Launch queued spawns of every project oldest first while the gates allow (stops at the first block; skips entries older than 24 h) / list the queue. An open orchestrator does this for its own project (after a worker ends and every 5 min) |
| `cloz-quota status\|check` | Spawns last hour / 24 h and workers alive vs `MAX_SPAWN_HOUR`, `MAX_SPAWN_DAY`, `MAX_CONCURRENT` |
| `cloz-usage-now` | Live plan % (5h, 7d) from Anthropic's undocumented usage endpoint, cached 60 s; budget falls back to clozpi's `usage.json` if it fails |
| `cloz-await <id>...` | Polls `inbox/<id>.md` (`CLOZ_TIMEOUT`, default 900 s); every `CLOZ_USAGE_EVERY` s (150) re-checks the budget and, if over, warns and files one urgent decision (never kills a worker); prints it; closes the pane; reports BLOCKED / gone / timeout |
| `cloz-finish <id>` / `--dead <id>` | Post-report step shared by `cloz-await` and the clozpi `crew-inbox` extension: prints the report once (mtime marker in `done/`), Jira mirror, usage row, closes the pane. `--dead`: worker vanished, prints the NOTIFY payload |
| `cloz-send [--now\|--after] <name> <msg>` | Agent-to-agent message prefixed `[from <agent>]`: mailbox `$CLOZ_DIR/steer/<name>/` if the pi worker is live, else `herdr agent prompt` (flags ignored there). See docs/STEERING.md |
| `cloz-ticket-check [file\|dir\|feature]...` (none = current feature) | Exit 0 if every ticket is a `.scratch/<feature>/issues/NN-*.md` with `Blocked by` and a `- [ ]` checkbox, else 6 with reasons. `cloz-spawn` runs it first (exit 6), then refuses a ticket with a blocker that is not DONE (exit 6). Escape: `CLOZ_ANY_TICKET=1` |
| `cloz-tutorial setup\|run <cmd>\|scenario <name>\|progress\|clean` | Sandbox and progress for the guided tutorial (`/cloz-tutorial`). Own repo and state, never starts agents. Scenarios: `done NN`, `fail NN`, `decision`, `bad-ticket`, `fix-ticket`, `reset` |
| `cloz-status [FEATURE\|ISSUES_DIR] [--detail\|--json\|--changed]` | 3-line human summary of a feature (`Estado` / `Necesito de ti` / `Siguiente`) from tickets, inbox, queue and decisions. Paste its output; do not write your own. See GUIDE.md `cloz-status` |
| `cloz-decide new` | Queue a decision: `--from`, `--title`, ≥2 `--opt`, `--why TEXT` and `--example TEXT` (one line each, shown before the question), `--type decision\|approval\|info` (approval needs `--preview FILE`), `--worker`, `--expires HOURS` (default now: none, today: 24, whenever: 72), `--supersedes ID`, optional `--urgency now\|today\|whenever` (default today), `--ctx`, `--rec`, `--default`, `--project`. Prints the id |
| `cloz-decide pending [--json] [--project P]` | Open decisions as ready `ask_user_question` payloads after a `NOTIFY HUMAN` line (`cloz-await` prints it too). `--json`: one JSON line per batch of at most 4 questions; all STALE ones are grouped in ONE question (`dismiss` → `cloz-decide answer <id> obsolete` for each id, or `keep`) |
| `cloz-decide list [--all] [--no-sweep] [--project P]` | Runs `sweep` first (unless `--no-sweep`), then open decisions most urgent first (`STALE`: see `sweep`); `--all` adds answered/superseded/unanswered; only decisions of project P (default: this repo, `all` = every one) |
| `cloz-decide show <id>` / `sweep` | Whole file / resolve expired `whenever` decisions with their default; mark STALE (with `stale_reason`) the expired rest, and those whose worker reported DONE after asking or whose pane record is left but the agent is gone. A STALE one created 3+ days ago is archived as `unanswered` (not an expired one with a default). Never decides `today`/`now` |
| `cloz-decide score <id>` / `mark <id> act\|ignore` | Ask the local model (jevos) if the decision needs a human (`new` does it too; ≥0.9 → `escalation: act`, ≤0.1 → `ignore`, else untouched; logged in `decisions/log.jsonl`) / set that mark by hand. Never closes |
| `cloz-decide answer <id> <text>` | Records the answer, moves the file to `decisions/done/` and messages the asking worker |
| `cloz-budget [--check]` | Weighted usage in the rolling window; `--check` exits 3 at `BLOCK_AT × LIMIT` |
| `cloz-doctor [--full]` | Health check of the planning flow without a model: deps, links, skills, drift vs `skills/UPSTREAM.sha`, gates with fixtures, guard tests; `--full` adds `tests/run.sh --all`. Exit 1 on FAIL |
| `cloz-wt <new, merge, drop, gc, list>` | One worktree+branch per worker, merged into `feat/<feature>` by `finish.sh`; `gc` cleans finished ones (see GATES.md) |
| `cloz-phase approve <step>` | Approves a `/cloz-plan` step (`spec`, `tickets`); refused unless a form was answered |
| `cloz-start` | Briefing (renames the herdr tab to `orchestrate-<repo>`; changes nothing else): budget, decisions, journal, agents, timers, git hygiene, pending reports |
| `cloz-progress <id> EMPIEZO\|SIGO\|ESPERO\|TERMINADA "<line>"` | Worker's append-only progress log (`$CLOZ_DIR/log/<id>.log`); the last line shows in `cloz-status` and `cloz-panel` |
| `cloz-heartbeat` | One pass over live workers: no signal (progress log, spawn time, worktree edits/commits) for `CLOZ_SILENT_MIN` (20) → `cloz-send` ping, up to `CLOZ_PING_MAX` (2), then ONE `whenever` decision. New signal resets. Skips reported, gone and waiting workers; never kills. State `$CLOZ_DIR/heartbeat/<id>`. Runs every 5 min inside the orchestrator's `crew-inbox` (pings stay with the worker; only the filed decision wakes the orchestrator) or from the per-project timer `deploy/cloz-heartbeat@.{service,timer}` (orchestrator closed). See GUIDE.md §5 |
| `cloz-panel [--port N\|--fg\|stop\|status]` | Web dashboard (Postgres + API + app) on 127.0.0.1:8780; see GUIDE.md §5 |
| `cloz-dream run\|due\|approve <patch>` | Out-of-band memory consolidation (`memory/`); launched only by the per-project systemd timer (`spawn` stays manual). See docs/DREAMING.md |
| `cloz-pref "<preference> — <why>"` | Appends a dated preference to `$CLOZ_DIR/prefs.md` |
| `cloz-export [out.tar]` / `cloz-import <tar> [old-repo-path=new-repo-path ...]` | Move state, own profiles and clozpi settings between machines (no credentials). Run `install.sh` on the new machine first |
| `cloz-usage-log snap\|report [N]` | Dataset of what each worker costs (also written by `spawn`/`finish`) |
| `cloz-tidy-check [repo]` | One line: does this repo need the `tidy` profile? Read-only; on SUGGESTED prints a `NOTIFY HUMAN` payload |
| `cloz-policy-check <id>` | Exit 7 only if the worker's diff adds a credential; files outside the ticket `Scope:` print a `note:` line (run by `cloz-finish`) |
| `cloz-jira epic\|sync\|move\|comment ...` | Best-effort Jira mirror; never blocks the flow. See GUIDE.md |
| `cloz-jevos install\|status\|ask` | Local decision model on 127.0.0.1:8017, free, no API key. See docs/DECISION-MODEL.md |
| `cloz-place <root> <profile>` / `cloz-agent-state` / `cloz-budget-watch` / `cloz-emit` | Internal helpers (pane placement, the six agent states, one budget check, dashboard event log); normally not run by hand |

Each worker pane runs in its own systemd scope capped at `CLOZ_WORKER_MEM` (default 8G): a runaway process is killed alone and `crew-inbox` tells the orchestrator. No user systemd = no cap.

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
  Done --> [*]: pane closed by cloz-finish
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
| Foreground `sleep` blocked by `guard` | Use `bg_run` |

## Token rules
One skill and one ticket per worker; reports 15 lines or fewer; paths instead of content; scripts for anything mechanical; cheapest viable role.
