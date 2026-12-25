# Cloz Crew guide

[← Home](../README.md) · [All docs](README.md) · [Reference](REFERENCE.md)

Walkthrough from zero to a finished feature. Exact formats and error tables are in [REFERENCE.md](REFERENCE.md). New and want to practice first? [TUTORIAL.md](TUTORIAL.md) (Spanish, with a safe sandbox).

## 1. Mental model

- **Orchestrator**: the one agent you talk to (one herdr tab). It never implements.
- **Worker**: a fresh agent in its own herdr pane, started with **one skill and one ticket path**. It writes a short report and stops.
- **Workers tab**: each project has its own herdr workspace (label = project dir name; reused if it exists, created otherwise). `cloz-spawn` puts every worker of a project in that workspace's `worker-<profile>` tab (one per profile, max 4 panes then `-2`) (created on first spawn, one pane per worker, never in the orchestrator's tab). `cloz-await` closes a pane once its report is read.
- **Ticket**: a file a stranger could execute alone (made by `cloz-tickets` inside `/cloz-plan`, stored in `.scratch/<feature>/issues/`).
- **State** lives outside your repo (see [section 11](#11-where-state-lives)) so project trees stay clean.

Workers are not "personalities". The skill defines what they do; the **profile** only picks the CLI, model, tools and which skills load.

## 2. Profiles

Files in `profiles/*.conf`. Yours go in `~/.config/cloz/profiles/` and win on the same name (`CLOZ_PROFILES_DIR` changes that dir).

| Profile | CLI / model | Skills loaded (`SKILLS`) | Use for |
|---|---|---|---|
| `explore` | pi (clozpi), haiku | `research` | Read-only exploration and research |
| `implement` | pi (clozpi), sonnet | `cloz-implement`, `tdd`, `ponytail` | Building a ticket (edits code, runs tests) |
| `review` | pi (clozpi), sonnet | `code-review` | Reviewing changes |
| `verify` | pi (clozpi), sonnet | `diagnosing-bugs` | Running checks, reporting evidence |
| `tidy` | pi (clozpi), sonnet | `cloz-tidy`, `work-unit-commits`, `resolving-merge-conflicts` | Git cleanup: inventory, then commits/push/branch deletes after your approval |
| `triage` | pi (clozpi), haiku | none | Inbox triage; never closes or approves |
| `docs` | pi (clozpi), sonnet | `writing-for-agents`, `domain-modeling` | Writes or updates documentation only |
| `security` | pi (clozpi), sonnet | `code-review` | Read-only review of secrets, permissions, risky patterns |
| `migrate` | pi (clozpi), haiku | `cloz-implement` | Mechanical repetitive changes (renames, bumps, codemods) |

Workers are named `<profile>-<task-id>` in herdr (e.g. `implement-03-login`, cut to 32 chars); `cloz-spawn` records the name in `$CLOZ_DIR/agents/<id>`, and `cloz-send`, `cloz-decide`, `cloz-status` look it up from the task-id.

- Keys: `DESCRIPTION KIND MODEL TOOLS MCP EXTENSIONS CONTEXT SKILLS` (`KIND` is `pi` or `claude`).
- Manage: `cloz-profiles list|show <name>|new <name> [from]`, or `/profiles` inside clozpi.
- Pick the cheapest profile that fits.
- `kind pi` workers start as **clozpi**: `cloz-spawn` runs `eval "$(clozpi --print-env)"` in the pane first, so herdr's `pi` resolves to the cloz-pi runtime. Skills are called `/skill:<name>`.
- `kind claude` still works; its prompts need approving unless you pass `CLOZ_AGENT_ARGS`.
- Profile skills are mandatory: `cloz-spawn` exits 1 before creating a pane if one is missing. Skills not in `~/.agents/skills` are looked up in the ponytail package dir (`CLOZ_PKG_SKILLS_DIR`).
- Every worker is called with its skill: the profile's `SKILLS` come preloaded (see the table), and `cloz-spawn <profile> <skill> ...` adds the ticket's skill (it is the one run as `/skill:<skill>`). Same name twice loads once. `cloz-profiles list` shows the SKILLS column.
- pi workers load only their task skill, `cloz-worker-report` and the profile's `SKILLS`, by path (smaller prompt, more cache hits). `CLOZ_ALL_SKILLS=1` disables this; `CLOZ_SKILLS_DIR` moves the skills dir (default `~/.agents/skills`).
- Spawn independent workers together so they share the warm cache.

### `tidy` profile (git cleanup)

"Tidy" = "ordenar": it tidies a repo's git state. Use it when a project piles up uncommitted WIP, unpushed work or stale branches. It works in two phases, run by the `cloz-tidy` skill:

1. **Inventory (read-only).** `git fetch --prune`, then per branch: merged? upstream gone? ahead/behind? Plus the uncommitted WIP. It writes a plan with one action per item (`commit`, `push`, `delete`, `keep`) and opens an `approval` in `cloz-decide`. The worker ends BLOCKED (and exits).
2. **Execute, only after you approve,** in a NEW worker (`<id>-apply`) that the orchestrator spawns with the saved plan (`$CLOZ_DIR/tidy-plan.md`). One commit per work unit (`work-unit-commits`), plain `git push`, `git branch -d` for merged branches. Anything outside the approved plan needs a new approval.

Hard limits: current repo only; never the default branch history or other people's branches; never `-D`, force push, `reset --hard`, `clean`, `stash` (the guard stops them); suspected secrets or build output are never committed. Conflicts go through `resolving-merge-conflicts`, non-trivial ones to you.

**Do I need it?** `cloz-tidy-check [repo]` prints one line: git counts (uncommitted files, merged branches, branches with deleted upstream, days since last commit) scored by the local model (`cloz-jevos`, see `docs/DECISION-MODEL.md`; score unmeasured). At P >= 0.7 (`THRESHOLD=`) it prints `SUGGESTED`. It only suggests: it never spawns. `cloz-start` shows it in its `Git hygiene` section. Without the model it prints the counts only.

`tidy` (ticket optional) and `explore` (free-form brief) skip the ticket gate (`scripts/lib/spawn.mts`, "Gate 0").

## 3. A feature end to end

| Step | Who | Command or skill | Result |
|---|---|---|---|
| 1. Idea | you | `/cloz-orchestrate "add X"` | Orchestrator starts its loop |
| 2. Grill | orchestrator + you | `cloz-grill-to-learn`, which runs `grilling` + `domain-modeling` (first step of `/cloz-plan`) | Open questions arrive as one form |
| 3. Spec and tickets | orchestrator | `/cloz-plan` (`cloz-spec` → `cloz-tickets` → `cloz-ticket-check`; each step printed, approved by form, then `cloz-phase approve`) | Tickets with blocking edges, verified |
| 4. Spawn | orchestrator | `cloz-spawn implement implement t01 .scratch/x/issues/01.md` | Prints `t01 <pane>` |
| 5. Await | orchestrator | `cloz-await t01 t02` | Prints each report, closes panes |
| 6. Route | orchestrator | by STATUS (below) | Next ticket, fix hint, or form |
| 7. Close | orchestrator | `code-review`, then report | 10 lines or fewer |

Independent tickets are spawned together (parallel panes). A ticket waits until all its blockers are DONE.

Routing by `STATUS` in the worker report:

| STATUS | Orchestrator does |
|---|---|
| `DONE` | Start the next ticket whose blockers are done |
| `FAIL` | Read only NOTES, `cloz-send <id> "<path or line>"` with a hint, `cloz-await` again (steering: [STEERING.md](STEERING.md)) |
| `FAIL` from an automatic review | Unmerged work: you get a decision. Work with no worktree: `cloz-finish` starts one fix worker by itself, and you get a decision if that fails. Details: [REFERENCE.md](REFERENCE.md#state-and-files) |
| `BLOCKED` | Decisions round trip (section 4) |

`cloz-await` also prints `<id>: agent gone, no report`, `<id>: BLOCKED (...)` or `<id>: timeout` (default 900 s, `CLOZ_TIMEOUT`).

### What happens to a report (`cloz-finish`)

`cloz-finish` runs each report through one LangGraph graph per repo + feature + ticket, saved in `$CLOZ_DIR/langgraph.db` (`scripts/lib/graph/flow.mts`; installed by `bootstrap.sh`). The graph waits for a report, gates it, then merges it, keeps it for review or judges a review, and publishes the result. It ends when the ticket's work is merged or discarded. Drawn by `cloz-finish --draw` (`tests/finish-graph-only.test.sh` fails if this copy goes stale):

```mermaid
%%{init: {'flowchart': {'curve': 'linear'}}}%%
graph TD;
	__start__([<p>__start__</p>]):::first
	wait_report(wait_report)
	check_report(check_report)
	merge_direct(merge_direct)
	keep_work(keep_work)
	judge_review(judge_review)
	merge_approved(merge_approved)
	publish(publish)
	launch_review(launch_review)
	__end__([<p>__end__</p>]):::last
	__start__ --> wait_report;
	keep_work --> publish;
	launch_review --> wait_report;
	merge_approved --> publish;
	merge_direct --> keep_work;
	wait_report --> check_report;
	check_report -.-> wait_report;
	check_report -.-> judge_review;
	check_report -.-> merge_direct;
	check_report -.-> keep_work;
	judge_review -.-> merge_approved;
	judge_review -.-> publish;
	publish -.-> launch_review;
	publish -.-> wait_report;
	publish -.-> __end__;
	classDef default fill:#f2f0ff,line-height:1.2;
	classDef first fill-opacity:0;
	classDef last fill:#bfb6fc;
```

**Recovering a ticket.**
- A `cloz-finish` that was killed: nothing to do, the orchestrator runs `cloz-finish --orphans` on start and every 5 min. By hand: `cloz-finish <id>` (judged anew, nothing half done is resumed) or `cloz-finish --orphans`.
- A "Ticket <id> cannot go on" decision: the saved thread does not fit the graph. Nothing is merged. `restore`: undo the graph change, run `cloz-finish <id>`. `hand`: merge it yourself (`cloz-wt merge <id>`, `cloz-wt drop <id>`). `drop`: `cloz-wt drop <id> --force` and launch it again.
- `OLD ENGINE WORK: <id>` (printed once per state dir, after the change of engine): that work was in review before the graph. Its next report is handled as usual; an `accept` answered earlier is not carried out, so merge by hand (`cloz-wt merge <id>`) or answer again.

**Changing the graph.** Saved threads keep step and state names, listed in `scripts/lib/graph/contract.json`. Add a name there when you add a step or field; never rename or remove one (a paused ticket could not go on). Decisions go in `finish.mts` steps, routing in `flow.mts`; a step may run again after a kill, so whatever it sends goes through `emit.sh`, `jira.sh` or `cloz-decide`, which do not repeat it. Then run `tests/finish-graph-change.test.sh` and paste the new drawing here.

**Going back to the old engine** (if the graph fails in real use): in `~/cloz-crew`, `git revert d0bf96234475` (the commit that made the graph the only engine; revert later commits on the same files first), then delete `$CLOZ_DIR/engine-graph`. Both engines use the same state files, so work in flight stays; the old one ignores `langgraph.db`.

### Task-ids and herdr agent names

`<task-id>` can be the full ticket basename, e.g. `01-adapter-multi-app`. herdr only accepts agent names `[a-z][a-z0-9_-]{0,31}`, so `cloz-spawn` derives one (`scripts/lib/names.sh`, `agent_name`): lowercase, other characters become `-`, prefix `t` when it does not start with a letter, and names over 32 chars are cut to 27 plus `-` and 4 checksum digits. An already valid name is unchanged (`t01` stays `t01`). Only herdr sees the derived name; inbox, panes, status, decisions and Jira keep the task-id. `cloz-send` and `cloz-decide` accept either (they map ids to names the same way); `$CLOZ_DIR/agents/<id>` records the name used. In herdr itself (`herdr agent read ...`) use the derived name. A worker is declared dead (`cloz-finish --dead`, `cloz-status` DEAD) only if herdr does not know its derived name AND its `panes/<id>` record is older than `CLOZ_DEAD_GRACE` seconds (default 90): spawn writes the record before the agent exists. After updating cloz-crew, restart the orchestrator clozpi so its `crew-inbox` extension is reloaded (the scripts are always current).

**Cross-project spawns report to the spawner.** The orchestrator session (`crew-inbox`) exports `CLOZ_ORCH_DIR` (its state dir); with it set, `cloz-spawn` run from another repo (`cd ../other && cloz-spawn ...`) keeps ALL state (inbox, panes, agents, meta, done, steer) under the spawner's dir, so the spawner receives the report and no other session consumes it. Task ids must be unique per spawner dir: reusing an id recorded by another project exits 1 ("id collision"). Restart the orchestrator clozpi after updating.

### Jira mirror

With `CLOZ_JIRA_PROJECT` set, spawn moves the issue to In Progress, a DONE report moves it to In Review, FAIL or BLOCKED adds a comment (map `$CLOZ_DIR/jira.tsv`, keyed by task-id). `cloz-jira` also resolves short aliases (`NN`, `tNN`) to the ticket recorded for them at spawn, so workers spawned as `t01` still move their issue. `cloz-jira sync` prints `<id> <KEY> (sprint N)` or `(no sprint: none active | add failed | CLOZ_JIRA_SPRINT=off)`, records the sprint in the map (`sprint:<id>`), and a later `sync` retries issues that never got one. Not verified against a real Jira: the stub tests only prove the right `jira` commands are issued.

### `cloz-spawn` exit codes

`cloz-spawn <profile> <skill> <id> <ticket>` needs herdr (`HERDR_ENV=1`).

| Code | Meaning | What to do |
|---|---|---|
| 0 | Worker launched, prints `<id> <pane>` | `cloz-await <id>` |
| 3 | Budget gate (only seen while draining, see below) | Wait for the window to reset |
| 4 | Gate blocked: spawn **queued**, prints `QUEUED ...` | An open orchestrator launches it; by hand: `cloz-spawn --drain` |
| 5 | Spawn quota (only seen while draining) | Wait, or raise `MAX_*` |
| 6 | Ticket gate: the ticket is not a valid `.scratch/<feature>/issues/NN-*.md` (see below) | Create it with `/cloz-plan`; check with `cloz-ticket-check` |
| 1 | Not in herdr, unknown profile, missing skill, worker not idle in 60 s | Fix and re-run |

Details: a normal spawn that hits the budget (3) or quota (5) gate is queued and exits **4**; 3 and 5 are what the same gates return when queuing is off (`--drain` uses that internally). `--force` skips the gates.

### The ticket gate (`cloz-ticket-check`)

Since the brief gate it also requires `.scratch/<feature>/spec.md` (exit 6 without it); `cloz-finish` blocks reports without a valid `STATUS:` or DONE evidence, and a diff that adds a credential (exit 7 from `scripts/policy-check.sh`) becomes BLOCKED by policy. Details and bypass: [GATES.md](GATES.md).

Why: Matt's human-only skills (the originals of `cloz-spec`, `cloz-tickets`, `cloz-implement`, `cloz-handoff`, `cloz-triage`, `cloz-wayfinder`) carry `disable-model-invocation: true` (checked in `~/.agents/skills/*/SKILL.md`). The model cannot invoke them, so before this gate it skipped the planning and wrote tickets by hand. Two fixes work together:

1. `skills/cloz-plan` has no such flag. It tells the model to read the step skills by path; `skills/cloz-*` hold trimmed copies of the human-only ones.
2. `cloz-spawn` runs `scripts/ticket-check.sh` first, before budget, queue or panes. A ticket is valid only if it is a file `NN-*.md` under `.scratch/<feature>/issues/`, has a `Blocked by` line (every number on it is a ticket in the same folder, with no cycles) and at least one `- [ ]` checkbox. Otherwise exit **6** with one reason per line. It checks shape, not quality. It then refuses (also exit 6) a ticket whose blockers are not all DONE in `cloz-status`.

`cloz-ticket-check <file|dir>...` is the same check on its own (exit 0 or 6); run it right after `cloz-tickets`. One deliberate exception: `CLOZ_ANY_TICKET=1` skips the check and prints a warning. `--force` does NOT skip it (it only skips budget and quota). Test: `tests/ticket-check.test.sh`.

Queue commands:

| Command | Does |
|---|---|
| `cloz-spawn --queue` (= `cloz-queue list`) | Lists queued spawns: id, profile, skill, project, reason |
| `cloz-spawn --drain` (= `cloz-queue drain`) | Launches queued spawns oldest first, stops at the first gate that still blocks; drops entries whose ticket file is gone |

While an orchestrator session is open, its project's queue drains by itself: after a worker ends and every 5 minutes, stopping at the first block. With every session closed nothing launches. `--drain` covers every project. An entry older than 24 h, or one that fails for another reason, stays queued and files one decision (`cloz-decide list`); the next drain carries out the answer. Details: [REFERENCE.md](REFERENCE.md#commands).

## Skills and health check

- **Cloz skills** (`skills/`, each ≤13 lines; mechanical rules live in scripts and gates, extra detail in [ORCHESTRATE-REF.md](ORCHESTRATE-REF.md)): `cloz-orchestrate`, `cloz-plan`, `cloz-worker-report`, `cloz-tidy`, `cloz-tutorial`, `cloz-grill-to-learn`.
- **Trimmed copies of Matt Pocock's human-only skills** (`disable-model-invocation: true`): `cloz-spec`, `cloz-tickets`, `cloz-implement`, `cloz-handoff`, `cloz-triage`, `cloz-wayfinder`. Hashes of the originals: `skills/UPSTREAM.sha`.
- **Callable originals** used as-is from `~/.agents/skills` (`grilling` has one local line pointing to `cloz-grill-to-learn`; an upstream update removes it): `grilling`, `domain-modeling`, `tdd`, `code-review`, `research`, `prototype`.
- **Planning flow**: `/cloz-plan` runs `cloz-grill-to-learn` (`grilling` + `domain-modeling`) → `cloz-spec` → `cloz-tickets` → `cloz-ticket-check`. Each step is printed as text, then a form, then `cloz-phase approve`. The pi guard (`pi/extensions/guard.ts`) blocks `ask_user_question` unless the same message has visible text.
- **`cloz-doctor [--full]`** checks the flow without a model (deps, links, skills, upstream drift, gates against fixtures, guard tests). Run it after `install.sh` or editing a skill; see [GATES.md](GATES.md).

## 4. Decisions

Workers never ask you directly. They file a decision:

```bash
cloz-decide new --from t01 --title "Cache TTL?" --urgency today \
  --ctx "Ticket does not say how long to cache." \
  --opt "A: 5 min" --opt "B: 1 h" --rec A --default "A is used"
# prints the decision id, e.g. 20250101-120000-t01-1234
```

The worker puts the id in NOTES and reports `STATUS: BLOCKED`.

| Command | Does |
|---|---|
| `new` | Files a decision, prints its id |
| `list [--all]` | Open decisions, most urgent first; runs `sweep` first; `--all` adds answered/superseded/unanswered |
| `show <id>` | Whole file (open or done) |
| `answer <id> "<text>"` | Records the answer, moves the file to `decisions/done/`, messages the asking worker if alive |
| `sweep` | Handles expired decisions (below) |

| Field | Values |
|---|---|
| `--type` | `decision` (pick an option, 2+ `--opt`), `approval` (yes/no on an artifact, needs `--preview FILE`), `info` (FYI, human acks) |
| `--urgency` | `now`, `today` (default), `whenever`; sorts the list |
| `--expires HOURS` | Default: `now` never, `today` 24, `whenever` 72 |
| `--default TEXT` | What happens if ignored; used by `sweep` only for `whenever` |
| `--supersedes ID` | Closes an older open decision as `superseded`, pointing to the new one |

Other flags: `--rec`, `--ctx`, `--project`, `--worker` (agent to notify, defaults to `--from`).

**Expiry and STALE.** After `expires_at`, `sweep` answers a `whenever` decision that has a default with that default. Anything else is marked `STALE` in `list` (so is a decision whose worker is gone or reported DONE). A `STALE` decision created 3 or more days ago is archived to `decisions/done/` as `unanswered`: no answer is recorded and no worker is messaged. An expired one that has a default, and one without a readable `created` date, stay open. `sweep` never decides `today`/`now` for you.

> A decision is marked STALE (`stale_reason` in its file) when it expires, when its worker reported DONE after asking, or when the worker's pane record is left but the agent is gone. Marking does not close it (archiving is above); `list` and `pending` run `sweep`, `--no-sweep` does not.

Round trip:

1. `cloz-decide list` shows open decisions.
2. The orchestrator reads them and asks you **one** form for all of them.
3. `cloz-decide answer <id> "<choice + reason>"` moves the file to `decisions/done/` and messages the worker.
4. If the worker was not alive to be messaged, `cloz-send <worker-id> "<path of decisions/done/<id>.md>"` tells it to continue.

### Steering a running worker

`cloz-send <id> "<msg>"` (or `/steer <id> <msg>` in clozpi) lands after the worker's current tool; `--after` waits for the end of its turn; `--now` aborts the running tool first (destructive). Details: [STEERING.md](STEERING.md).

The inbox is global: decisions from every project and agent land in one list.

### Orchestrator model per phase

On by default in the pi orchestrator (`pi/extensions/crew-inbox.ts`), only with herdr; workers are never affected.

- `claude-opus-5-6` (`CLOZ_MODEL_THINK`): your messages, FAIL, BLOCKED, dead workers, budget notices, filed decisions and the `/corte` summary (switched before it is written, even after a routine DONE; if not available, the cut goes on with the current model).
- `claude-sonnet-5-6` (`CLOZ_MODEL_ROUTINE`): DONE reports with nothing to decide.

A model outside the pair (your `/model` choice) is left alone, and a running turn is never downgraded. If the wanted model is not available the session keeps its model and says so once. Turn it off with `CLOZ_MODEL_SWITCH=0` or `/model-switch off`. Each switch is logged in `events.jsonl` as `model.switched` (time, from, to, trigger; no message text).

### Notice to delegate

The pi orchestrator gets a short notice asking it to delegate a separate block it has not started, and to finish the current task itself if it is nearly done or needs what it already read (`pi/extensions/delegate-notice.ts`). It never blocks and never starts a turn; workers and ordinary sessions never see it.

- 20 own tool calls in a row (read, search, run, edit; cloz commands and question forms do not count). Restarts when a worker is spawned or queued (`--queue`, `--help` and a drain that launches nothing do not count), or you write. `DELEGATE_AFTER` / `CLOZ_DELEGATE_AFTER`.
- Context at 80000 tokens or more, once until it falls below again. Unknown size never triggers it. `DELEGATE_CONTEXT` / `CLOZ_DELEGATE_CONTEXT`.

Set the limits in `~/.config/cloz/budget.conf` (the env var wins); 0 turns one off. Each notice is logged in `events.jsonl` as `delegate.notice` with `reason`, `n` and `delegated` (1 if a delegation followed within 5 tool calls).

## 5. Budget, quotas, queue, live usage

Every `cloz-spawn` checks these gates (exit codes in section 3). Config: `~/.config/cloz/budget.conf`. Key names and formats: [REFERENCE.md](REFERENCE.md#commands).

| Command | Shows / does | Gate |
|---|---|---|
| `cloz-budget [--check]` | Weighted token units over `WINDOW_HOURS` (5) from Claude Code logs and pi sessions, plus plan % | `--check` exits 3 at `BLOCK_AT` (0.9) of `LIMIT`, or plan 5h % >= `BLOCK_PCT` (90), or 7d % >= `BLOCK_PCT_7D` (95) |
| `cloz-usage-now` | Live plan % (5h, 7d) from Anthropic's undocumented usage endpoint, using the pi login token; cached 60 s | Feeds `cloz-budget`; if it fails, budget uses clozpi's `usage.json` when younger than `USAGE_MAX_AGE_MIN` (30) |
| `cloz-quota status\|check` | Spawns last hour / 24 h and workers alive | `check` exits 5 over `MAX_SPAWN_HOUR` (8), `MAX_SPAWN_DAY` (60) or `MAX_CONCURRENT` (4) |
| `cloz-queue list\|drain` | Spawns waiting for a gate (same as `cloz-spawn --queue` / `--drain`) | n/a |

- Weights: haiku 1, sonnet 3, opus 15; token kinds input 1, cache write 1.25, cache read 0.1, output 5.
- `LIMIT=0` turns the units gate off (the line says `LIMIT off`): the real plan % is the gate.
- While waiting, `cloz-await` re-checks every `CLOZ_USAGE_EVERY` s (150). If a limit is hit mid-run it warns and files one `now` decision (wait / stop-low / force). It never kills a worker.
- Override one spawn with `cloz-spawn --force ...`.
- The plan % is account-wide; the weighted units are exact but only see this machine.

### `cloz-panel` / `cloz-dashboard`: web dashboard

`cloz-panel` starts (or just prints the URL of) the dashboard at http://127.0.0.1:8780: Overview, Workers (with detail and final report), Tasks and Activity, live via SSE. It runs in the background; `cloz-panel stop|status`, `--port N`, `--fg` for the foreground. It starts the Postgres container (`postgres-dev`) if it is down. Scripts write events to `$CLOZ_HOME/events.jsonl` (`scripts/emit.sh`); the backend (`dashboard/backend`) ingests them into Postgres. The browser tab shows `(n) Cloz` and a red favicon when something needs you. Read-only: answer decisions with `cloz-decide`. Tests: `tests/dashboard.test.sh`, `tests/emit.test.sh`.

### `cloz-web`: inbox and wait graph

`cloz-web` (`scripts/web.sh`, port `CLOZ_WEB_PORT`, default 8787, 127.0.0.1, GET only) serves a page plus `/state.json` over every project under `$CLOZ_HOME` that has an `inbox/`. Per project: `agents` (id, state, intent, last), `inbox` (open decisions of the project or unscoped, and pending messages to `human`), `waits` (`{from,to}` per pending message in `messages.jsonl`) and `nodes` (the graph: agents with a live pane plus anyone on a wait edge; idle, reviewed or dead agents are left out). A failing project returns `error`. Refreshes every 5 s.
The six states: `trabajando`, `esperando-humano`, `esperando-agente`, `bloqueado`, `listo-para-revisar`, `muerto` (one derivation, `scripts/lib/agent-state.sh`, shared with `cloz-status`).

### `cloz-heartbeat`: silent workers

A worker that stops writing is not an error, so nothing else notices it. `cloz-heartbeat` (`scripts/heartbeat.sh`, no model) checks every live worker: the newest of its progress log (`cloz-progress`), its spawn time and its worktree edits/commits is the *signal*. No signal for `CLOZ_SILENT_MIN` minutes (default 20) → one `cloz-send` ping per silent window, at most `CLOZ_PING_MAX` (2); after that ONE `whenever` decision ("`<id>` silent for N min") and no more pings. Any new signal resets the count. It skips workers that already reported, are gone, or wait on a human or an agent, and it never kills or closes anything. State: `$CLOZ_DIR/heartbeat/<id>`. If the worker ends, its decision turns STALE (see §4).

Who runs it: the `crew-inbox` extension of the orchestrator, every 5 min while workers run (pings stay between script and worker; only the filed decision is pushed to the orchestrator, to keep its context small). With the orchestrator closed nothing runs it, unless you install the optional per-project systemd timer, same as `cloz-dream`:
```bash
cp deploy/cloz-heartbeat@.* ~/.config/systemd/user/
systemctl --user enable --now "cloz-heartbeat@$(systemd-escape -p "$PWD").timer"   # run inside the project repo
```
Tested with a mocked herdr (`tests/heartbeat.test.sh`); not yet with a real silent worker.

### `cloz-status`: the summary the human reads

`cloz-status [ISSUES_DIR]` prints the state of a feature in at most 3 lines. The orchestrator pastes it; it does not write its own summary. It is a **view**: it stores nothing and only reads existing state (ROADMAP #3 `cloz-board`).

```
Estado: 2/4 listos · 1 en curso (03) · 1 esperando (04)
Necesito de ti: 1 decisión(es) abierta(s) (1 urgente); fallidos 02
Siguiente: esperar 03
```

| Line | Meaning | Shown when |
|---|---|---|
| `Estado:` | Done/total, then a count and the ticket numbers per non-done state | always |
| `Necesito de ti:` | Open decisions (urgent ones in brackets) and tickets in FAIL, BLOCKED, DEAD or QUEUED, or HELD with no fix in progress | only if something needs the human |
| `Siguiente:` | `lanzar <ready tickets>`, else `esperar <running>`, else `todo listo: /code-review`, else `esperar review de <tickets>`, else "need your answer" | always |

Ticket states:

| State | How it is derived |
|---|---|
| `DONE` / `FAIL` / `BLOCKED` | `STATUS:` line of `$CLOZ_DIR/inbox/<id>.md`. `BLOCKED` also for a `DONE` blocked by policy or merge conflict, until merged |
| `REVIEW` | Reported `DONE`, not merged yet (`$CLOZ_DIR/review/<id>`): waiting for its review. Not counted as done, does not free dependents |
| `HELD` | Reported `DONE`, but `inbox/<id>-review.md` says `FAIL` or `BLOCKED` (for `NN`/`tNN` ids, only a review not older than the spawn), or the review of unmerged work died or was not launched. Unmerged work stays `HELD` until it is merged: by its approved fix, by answering `accept`, or `cloz-wt merge <id>`. Not counted as done, does not free dependents. It is `DONE` again when its fix ticket (`Fix-of:`, or a fix of that fix) is `DONE` with a `DONE` review, or you answer the decision of the failed review (the original's or the fix's) with an answer starting with `accept`; `fix`, `drop`, `obsolete`, free text and an archived or stale unanswered decision release nothing. `--detail` and `--json` (`held`) give the reason |
| `RUNNING` | Pane recorded in `$CLOZ_DIR/panes/<id>` and no report yet (a report without a valid `STATUS:` also counts as running) |
| `DEAD` | Pane recorded but `herdr agent get <id>` fails (only checked inside herdr) |
| `QUEUED` | Waiting in `$S/queue/` for this project (budget or quota block) |
| `READY` | No worker yet and every blocker is `DONE` |
| `WAITING` | No worker yet and at least one blocker is not `DONE` |

How it knows the tickets: it reads `.scratch/<feature>/issues/NN-*.md` and the `**Blocked by:**` line that `cloz-tickets` writes (`None` = no blockers; two-digit numbers are the blockers). A worker belongs to a ticket when its task-id is the ticket file name without `.md` (preferred, any length), its number `NN`, or `tNN`. The short forms count only when `cloz-spawn` (or the queue) recorded that very ticket file for the id (`$CLOZ_DIR/tickets/<id>`) and the report is not older than that spawn; otherwise they are ignored, never deleted. Use one of those in `cloz-spawn`, otherwise the ticket shows as READY even while its worker runs.

Flags: `--detail` (one line per ticket with worker and blockers), `--json` (machine form), `--changed` (prints nothing if the summary equals the last one printed; remembers it in `$CLOZ_DIR/status.last`, so use it for polling and not for a manual look). The argument is a path or a feature name (`cloz-status app-roles-push`). With no argument: `$CLOZ_FEATURE`, else the only feature, else the **most recently touched** one (newest ticket file), and stderr says which was chosen and how to override it. `cloz-ticket-check` follows the same rule.

Re-spawning an id moves its old `inbox/<id>.md` to `$CLOZ_DIR/archive/<id>.<time>.md` (a refused, queued or failed spawn leaves it in place). Workers older than `tickets/<id>` are proven by `$CLOZ_DIR/wt/<id>.env` (same feature). Test: `tests/status.test.sh`.

## 6. After a reboot

Run `cloz-start`. It prints budget and quota, queued spawns, open decisions, the last journal lines, live agents, timers and reports waiting per project. It changes nothing. An orchestrator opened afterwards drains its project's queue; `cloz-spawn --drain` covers the rest.

## 7. Learning mode

`cloz-grill-to-learn` is the default grilling mode (`/cloz-plan` and plain `grilling` both use it), so that **you** build judgment:

1. Before each form you see a map: goal, decided, now, left. The agent marks a decision as important if it is hard to undo, affects other people, data, money or security, or many others depend on it. It decides the rest and lists it for you to veto. You reason in depth through the 1-2 most important.
2. It explains the case and each option first, then asks about your context, not the technical answer. "No lo sé" is valid and gets a simpler example.
3. It then gives its recommendation and when it would be wrong; you say whether that applies to you.
4. Important decisions get a second look later, from another angle (never the same question again). At the end you see every decision and can reopen one.
5. You keep one rule of thumb per in-depth decision in `~/learning/records/NNNN-*.md` (personal, outside the repo), reused in later sessions.

In a hurry? Say so and that session uses the normal form.

## 8. Token rules

One skill and one ticket per worker. Reports 15 lines or fewer. Send paths, never pasted content. Anything mechanical is a script. Use the cheapest role that works.

## 9. Prompts and guards

**`rm` without confirmation (`CLOZ_RM_SAFE`).** clozpi's `guard` extension asks before destructive shell commands, except removals whose targets are all temporary or regenerable: under `/tmp`, `/var/tmp` or `/dev/shm` (never the directory itself), or under a directory named `node_modules`, `dist`, `build`, `.vite`, `.cache`, `coverage`, `__pycache__`, `test-results` or `playwright-report` (never `.cache` directly under your home: it holds downloaded models). A single plain `rm` also allows targets inside the current directory (never the directory itself). In a compound command (`&&`, `;`, `|`, several lines) the current directory does not count; a variable counts only if the same command assigns it from `mktemp` or a literal temporary path (never a variable already in the environment; `$D/x` only if the assignment surely runs). A relative target after a `cd` needs a literal `cd` path. It also asks when the command creates links or moves files, sources a file and targets a variable, or has a quoted or commented heredoc. It still asks for `..`, `~`, globs outside a temporary root, `eval`, `sh -c`, `xargs`, `find -delete`, git or database matches, and anything it does not understand (including the word `rm` in quotes or comments). Symlinks are resolved, so a link pointing outside is not safe. Set `CLOZ_RM_SAFE` (`:`-separated; absolute entry = root, otherwise a directory name) in the shell that starts clozpi, e.g. `export CLOZ_RM_SAFE=/tmp:node_modules:dist`. Setting it replaces the default list. Code: `pi/lib/safe-rm.ts`.

**Foreground `sleep` is blocked.** `guard` refuses `sleep` of 30 s or more (it freezes the turn, so steering cannot land). Use `bg_run`, which notifies on completion.

**Claude Code "external directory" prompt (`cloz-claude-dirs`).** That prompt comes from Claude Code, not pi: it appears when a claude worker touches a directory outside its cwd. `cloz-claude-dirs [settings.json]` (default `~/.claude/settings.json`) merges into `.permissions.additionalDirectories` the paths in `config/claude-dirs.json` (`~` expands) plus every git repo directly under `$HOME`; anything else still prompts. It is idempotent and `install.sh` runs it, so to allow another directory edit `config/claude-dirs.json` and rerun `cloz-claude-dirs` (or `install.sh`); a new repo in `~` needs a rerun too.

**Questions.** `ask_user_question` prints the full questions, options and previews in the transcript, so you can read them after answering. Reports reach only the orchestrator pane that spawned the worker (`crew-inbox`); a worker spawned outside herdr (e.g. the dream timer) has no owner, so the first session that sees its report or dead pane claims it (`orchs/<id>.<mtime>.claim`) and the others skip it; see "Cross-project spawns" above.

## 10. Troubleshooting

See the table in [REFERENCE.md](REFERENCE.md#troubleshooting). Most common: not inside herdr (`HERDR_ENV` must be `1`) and command not found (run `~/cloz-crew/install.sh`).

## 11. Where state lives

Root is `${CLOZ_HOME:-~/.local/state/cloz}` (`$S`). Per-project dir `$CLOZ_DIR` = `$S/<project>-<hash>/`, where hash is a checksum of the repo path.

| Path | Written by | Holds | Lifetime |
|---|---|---|---|
| `$CLOZ_DIR/inbox/<id>.md` | worker | Its report | Kept; never deleted by the scripts (a re-spawn of the id moves it to `archive/`). `cloz-await` only reads it. `cloz-start` counts these |
| `$CLOZ_DIR/status.last` | `cloz-status --changed` | Checksum of the last summary printed | Overwritten |
| `$CLOZ_DIR/meta/<id>.json` | `cloz-spawn` (via `usage-log start`) | Profile, skill, plan % at spawn | Kept |
| `$S/decisions/<id>.md` | `cloz-decide new` | Open decision | Until answered, superseded or swept |
| `$S/decisions/done/<id>.md` | `cloz-decide answer` / `sweep` / `--supersedes` | Answered, superseded or unanswered (archived) decision | Kept |
| `$S/queue/<ts>-<id>.json` | `cloz-spawn` (via `cloz-queue add`) | Blocked spawn request | Until launched (drain or by hand), removed by a decision, or dropped when its ticket is gone |
| `$S/spawns.jsonl` | `cloz-spawn` (via `cloz-quota record`) | One line per launched worker | Append-only; quotas read the last 24 h |
| `$S/usage-live.json` | `cloz-usage-now` | Cached live plan % | Overwritten, 60 s cache |
| `~/.local/state/cloz/usage.jsonl` | `cloz-await` (via `usage-log record`) | Per-worker cost row | Append-only, one row per run. In `CLOZ_HOME`; `CLOZ_USAGE_LOG` overrides the path |
| `$S/journal.md` | unverified: no script writes it | Read by `cloz-start` (last 15 lines) | n/a |

Not in `$S`: `~/.config/cloz/budget.conf` and `~/.config/cloz/profiles/` (your config), `~/.pi/agent/` (clozpi sessions, `auth.json`, `usage.json`).

Next: run `/cloz-tutorial` to practice with safe commands, or `/cloz-orchestrate <idea>` for the real thing.
