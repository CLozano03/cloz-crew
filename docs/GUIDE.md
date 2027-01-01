# Cloz Crew guide

[← Home](../README.md) · [All docs](README.md) · [Reference](REFERENCE.md)

Walkthrough from zero to a finished feature. Exact formats and error tables are in [REFERENCE.md](REFERENCE.md). New and want to practice first? [TUTORIAL.md](TUTORIAL.md) (Spanish, with a safe sandbox).

## 1. Mental model

- **Orchestrator**: the one agent you talk to (one herdr tab). It never implements.
- **Worker**: a fresh agent in its own herdr pane, started with **one skill and one ticket path**. It writes a short report and stops.
- **Workers tab**: each project has its own herdr workspace (label = project dir name; reused if it exists, created otherwise). `cloz-spawn` puts every worker of a project in that workspace's `worker-<profile>` tab (one per profile, max 4 panes then `-2`) (created on first spawn, one pane per worker, never in the orchestrator's tab). `cloz-finish` closes a worker's pane once its report is handled.
- **Ticket**: a file a stranger could execute alone (made by `cloz-tickets` inside `/skill:cloz-plan`, stored in `.scratch/<feature>/issues/`).
- **State** lives outside your repo (see [section 11](#11-where-state-lives)) so project trees stay clean.

Workers are not "personalities". The skill defines what they do; the **profile** only picks the CLI, model, tools and which skills load.

## 2. Profiles

Files in `profiles/*.conf`. Yours go in `~/.config/cloz/profiles/` and win on the same name (`CLOZ_PROFILES_DIR` changes that dir).

| Profile | CLI / model | Skills loaded (`SKILLS`) | Use for |
|---|---|---|---|
| `explore` | pi (clozpi), haiku | `research` | Read-only exploration and research |
| `research` | pi (clozpi), sonnet | none (skill given at spawn) | Web research with sources; no shell; its DONE is fact-checked by `cloz-source-review` |
| `implement` | pi (clozpi), sonnet | `cloz-implement`, `tdd`, `ponytail` | Building a ticket (edits code, runs tests) |
| `review` | pi (clozpi), sonnet | `code-review` | Reviewing changes, including security (secrets, permissions, risky patterns) |
| `tidy` | pi (clozpi), sonnet | `cloz-tidy`, `work-unit-commits`, `resolving-merge-conflicts` | Git cleanup: inventory, then commits/push/branch deletes after your approval |
| `docs` | pi (clozpi), sonnet | `writing-for-agents`, `domain-modeling` | Writes or updates documentation only |
| `migrate` | pi (clozpi), haiku | `cloz-implement` | Mechanical repetitive changes (renames, bumps, codemods) |

Workers are named `<profile>-<task-id>` in herdr (e.g. `implement-03-login`, cut to 32 chars); `cloz-spawn` records the name in `$CLOZ_DIR/agents/<id>`, and `cloz-send`, `cloz-decide`, `cloz-status` look it up from the task-id.

- Keys: `DESCRIPTION KIND MODEL TOOLS MCP EXTENSIONS PACKAGES CONTEXT SKILLS DENY AUTO_REVIEW REVIEW` (`KIND` is `pi` or `claude`; meaning in `scripts/profiles.sh`).
- Manage: `cloz-profiles list|show <name>|new <name> [from]`, or `/profiles` inside clozpi.
- Pick the cheapest profile that fits.
- `kind pi` workers start as **clozpi**: `cloz-spawn` runs `eval "$(clozpi --print-env)"` in the pane first, so herdr's `pi` resolves to the cloz-pi runtime. Skills are called `/skill:<name>`.
- `kind claude` still works; its prompts need approving unless you pass `CLOZ_AGENT_ARGS`.
- Profile skills are mandatory: `cloz-spawn` exits 1 before creating a pane if one is missing. Skills not in `~/.agents/skills` are looked up in the ponytail package dir (`CLOZ_PKG_SKILLS_DIR`).
- A pi worker loads only the ticket's skill (run as `/skill:<skill>`), `cloz-worker-report` and the profile's `SKILLS`, by path (smaller prompt, more cache hits). `CLOZ_ALL_SKILLS=1` disables this; `CLOZ_SKILLS_DIR` moves the skills dir (default `~/.agents/skills`).
- Spawn independent workers together so they share the warm cache.

### `tidy` profile (git cleanup)

"Tidy" = "ordenar": it tidies a repo's git state. Use it when a project piles up uncommitted WIP, unpushed work or stale branches. It works in two phases, run by the `cloz-tidy` skill:

1. **Inventory (read-only).** `git fetch --prune`, then per branch: merged? upstream gone? ahead/behind? Plus the uncommitted WIP. It writes a plan with one action per item (`commit`, `push`, `delete`, `keep`) and opens an `approval` in `cloz-decide`. The worker ends BLOCKED (and exits).
2. **Execute, only after you approve,** in a NEW worker (`<id>-apply`) that the orchestrator spawns with the saved plan (`$CLOZ_DIR/tidy-plan.md`). One commit per work unit (`work-unit-commits`), plain `git push`, `git branch -d` for merged branches. Anything outside the approved plan needs a new approval.

Hard limits: current repo only; never the default branch history or other people's branches; never `-D`, force push, `reset --hard`, `clean`, `stash` (skill rules; the guard refuses `stash`, `reset --hard`, `clean`, force push and `-D`, see [GATES.md](GATES.md). It also refuses `git rebase` and asks no one, so a tidy worker cannot finish a conflict that needs a rebase, nor edit code files to resolve one: it reports it); suspected secrets or build output are never committed. Conflicts go through `resolving-merge-conflicts`, non-trivial ones to you.

**Do I need it?** `cloz-tidy-check [repo]` prints one line: git counts (uncommitted files, merged branches, branches with deleted upstream, days since last commit). Rule: it prints `SUGGESTED` when merged plus gone branches are 3 or more, or uncommitted files are 10 or more. It only suggests: it never spawns. `cloz-start` shows it in its `Git hygiene` section.

`tidy` (ticket optional) and `explore` (free-form brief) skip the ticket gate, and so does `research` when given a brief instead of a ticket (`scripts/lib/spawn.mts`, "Gate 0").

### `research` profile (web research, work that is not code)

For a question whose answer is a document: a market, a library, a competitor. Any git repo works; for work with no code, `git init` an empty folder and start `clozpi` there.

1. Write a brief of 10 lines or fewer: the questions, the rules (a URL next to each claim, say what was not found) and the **absolute path of the `.md` to write**.
2. `cloz-spawn research research <id> <brief>`. It searches and reads pages and PDFs through the `pi-web-access` package (pinned; no API key needed).
3. Its DONE launches `<id>-review` with `cloz-source-review`, which opens the sources and gives a verdict per key claim.
4. A review `FAIL` on a brief files a decision: there is no automatic fix, because that needs a ticket. Spawn it again with the review report in the brief, and expect a new review: a rewrite can add new errors.

`explore` is for code and local files. Start with **one** `research` worker: in the first trial, splitting the work did not beat a single agent ([data, Spanish](research/sota/orquestacion-multiagente.md)).

Limits:
- No shell, so a hostile page has nothing to run commands with. It can still read your files and open URLs, so a page could try to leak something: this is not a sandbox. Keep secrets out of the brief.
- It writes only `.md` files inside the repo, and cannot run `cloz-progress`, `cloz-decide` or `wc`: a question for you arrives as `BLOCKED` in its report.
- The keyless search is rate limited (HTTP 429): run few of these at once.

## 3. A feature end to end

| Step | Who | Command or skill | Result |
|---|---|---|---|
| 1. Idea | you | `/skill:cloz-orchestrate "add X"` | Orchestrator starts its loop |
| 2. Grill | orchestrator + you | `cloz-grill-to-learn`, which runs `grilling` + `domain-modeling` (first step of `/skill:cloz-plan`) | Open questions arrive as one form |
| 3. Spec and tickets | orchestrator | `/skill:cloz-plan` (`cloz-spec` → `cloz-tickets` → `cloz-ticket-check`; each step shown as the final message, approved by form after your reply, then `cloz-phase approve`) | Tickets with blocking edges, verified |
| 4. Spawn | orchestrator | `cloz-spawn implement implement t01 .scratch/x/issues/01.md` | Prints `t01 <pane>` |
| 5. Reports | orchestrator | pushed by `crew-inbox` (other harnesses: `cloz-await t01 t02`) | Each report is printed, the pane closed |
| 6. Route | orchestrator | by STATUS (below) | Next ticket, fix hint, or form |
| 7. Close | orchestrator | `code-review`, then `cloz-update-docs` if the spec changed something people use, then report | 10 lines or fewer |

Independent tickets are spawned together (parallel panes). A ticket waits until all its blockers are DONE.

Routing by `STATUS` in the worker report:

| STATUS | Orchestrator does |
|---|---|
| `DONE` | Start the next ticket whose blockers are done (one `IN REVIEW` is not done yet) |
| `FAIL` | Read only NOTES, add a hint to the ticket and `cloz-spawn` the same id again (its worktree is kept and reused; the reported pane is already closed) |
| `FAIL` from an automatic review | `cloz-finish` starts one fix worker by itself; you get a decision if that is not possible or the fix fails (below) |
| `BLOCKED` | Decisions round trip (section 4) |

Without `crew-inbox`, `cloz-await` also prints `<id>: agent gone, no report`, `<id>: BLOCKED (...)` or `<id>: timeout` (default 900 s, `CLOZ_TIMEOUT`).

### What happens to a report (`cloz-finish`)

The life of a ticket:

1. **Report.** The worker writes `inbox/<id>.md` and stops. A report without a valid `STATUS:`, a DONE without evidence or a diff that adds a credential is BLOCKED by policy: you are asked.
2. **Review.** A passing DONE stays on its branch, `IN REVIEW`, until a `review` worker reports DONE; then it is merged into `feat/<feature>`. Without a review (profile with `AUTO_REVIEW=0`, `CLOZ_AUTO_REVIEW=0`, or a ticket with `**Review:** no (reason)`, unless the report has a `RISK:` line) it is merged at once.
3. **Fix.** A review FAIL launches one fix ticket (`NN-fix-*.md`) on the ticket's branch, with the original profile and skill; approving it merges both. `CLOZ_AUTO_FIX=0` disables it.
4. **Question.** Review BLOCKED or dead, a second failure, a merge conflict or a fix that cannot be launched: nothing is merged and you are asked. Answering `accept` to a review decision merges the work it was about.

Exact merge and hold rules: [GATES.md](GATES.md#worktree-per-worker-cloz-wt-scriptswtsh).

`cloz-finish` runs each report through one LangGraph graph per repo + feature + ticket, saved in `$CLOZ_DIR/langgraph.db` (`scripts/lib/graph/flow.mts`; installed by `bootstrap.sh`, which also bundles LangGraph into one file, `scripts/lib/graph/bundle.mjs`: without a bundle made from the current lock file it loads `node_modules`, only slower, and `cloz-doctor` warns). The graph waits for a report, gates it, then merges it, keeps it for review or judges a review, and publishes the result. It ends when the ticket's work is merged or discarded. Drawn by `cloz-finish --draw` (`tests/finish-graph-only.test.sh` fails if this copy goes stale):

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
- A "Ticket <id> cannot go on" decision: the saved thread does not fit the graph. Nothing is merged. If the graph changed: `restore` (undo the change, run `cloz-finish <id>`) or `hand` (handle it yourself). If the thread has no step left: `hand` (check the branch, `cloz-wt merge <id>`, `cloz-wt drop <id>`) or `drop` (`cloz-wt drop <id> --force`, launch it again).
- `OLD ENGINE WORK: <id>` (printed once per state dir, after the change of engine): that work was in review before the graph. Its next report is handled as usual; an `accept` answered earlier is not carried out, so merge by hand (`cloz-wt merge <id>`) or answer again.

**Changing the graph.** Saved threads keep step and state names, listed in `scripts/lib/graph/contract.json`. Add a name there when you add a step or field; never rename or remove one (a paused ticket could not go on). Decisions go in `finish.mts` steps, routing in `flow.mts`; a step may run again after a kill, so whatever it sends goes through `emit.sh`, `jira.sh` or `cloz-decide`, which do not repeat it. Then run `tests/finish-graph-change.test.sh` and paste the new drawing here.

**Going back to the old engine** (if the graph fails in real use): in `~/cloz-crew`, `git revert d0bf96234475` (the commit that made the graph the only engine; revert later commits on the same files first), then delete `$CLOZ_DIR/engine-graph`. Both engines use the same state files, so work in flight stays; the old one ignores `langgraph.db`.

### Task-ids and herdr agent names

`<task-id>` can be the full ticket basename, e.g. `01-adapter-multi-app`. herdr only accepts agent names `[a-z][a-z0-9_-]{0,31}`, so `cloz-spawn` derives one (`scripts/lib/names.sh`, `agent_name`): lowercase, other characters become `-`, prefix `t` when it does not start with a letter, and names over 32 chars are cut to 27 plus `-` and 4 checksum digits. An already valid name is unchanged (`t01` stays `t01`). Only herdr sees the derived name; inbox, panes, status, decisions and Jira keep the task-id. `cloz-send` and `cloz-decide` accept either (they map ids to names the same way); `$CLOZ_DIR/agents/<id>` records the name used. In herdr itself (`herdr agent read ...`) use the derived name. A worker is declared dead (`cloz-finish --dead`, `cloz-status` DEAD) only if herdr does not know its derived name AND its `panes/<id>` record is older than `CLOZ_DEAD_GRACE` seconds (default 90): spawn writes the record before the agent exists. After updating cloz-crew, restart the orchestrator clozpi so its extensions are reloaded (the scripts are always current).

**Cross-project spawns report to the spawner.** The orchestrator session (`crew-inbox`) exports `CLOZ_ORCH_DIR` (its state dir); with it set, `cloz-spawn` run from another repo (`cd ../other && cloz-spawn ...`) keeps ALL state (inbox, panes, agents, meta, done, steer) under the spawner's dir, so the spawner receives the report and no other session consumes it. Task ids must be unique per spawner dir: reusing an id recorded by another project exits 1 ("id collision").

### Jira mirror

With `CLOZ_JIRA_PROJECT` set, spawn moves the issue to In Progress, a DONE report moves it to In Review, FAIL or BLOCKED adds a comment (map `$CLOZ_DIR/jira.tsv`, keyed by task-id). `cloz-jira` also resolves short aliases (`NN`, `tNN`) to the ticket recorded for them at spawn, so workers spawned as `t01` still move their issue. `cloz-jira sync` prints `<id> <KEY> (sprint N)` or `(no sprint: none active | add failed | CLOZ_JIRA_SPRINT=off)`, records the sprint in the map (`sprint:<id>`), and a later `sync` retries issues that never got one. Not verified against a real Jira: the stub tests only prove the right `jira` commands are issued.

### `cloz-spawn` exit codes

`cloz-spawn <profile> <skill> <id> <ticket>` needs herdr (`HERDR_ENV=1`).

| Code | Meaning | What to do |
|---|---|---|
| 0 | Worker launched, prints `<id> <pane>` | End the turn: the report is pushed (without `crew-inbox`: `cloz-await <id>`) |
| 3 | Budget gate (only seen while draining, see below) | Wait for the window to reset |
| 4 | Gate blocked: spawn **queued**, prints `QUEUED ...` | An open orchestrator launches it; by hand: `cloz-spawn --drain` |
| 5 | Spawn quota (only seen while draining) | Wait, or raise `MAX_*` |
| 6 | Ticket gate: not a valid ticket, or a blocker is not DONE (see below) | Create it with `/skill:cloz-plan`; check with `cloz-ticket-check` |
| 1 | Not in herdr, unknown profile, missing skill, worker not idle in 60 s | Fix and re-run |

Details: a normal spawn that hits the budget (3) or quota (5) gate is queued and exits **4**; 3 and 5 are what the same gates return when queuing is off (`--drain` uses that internally). `--force` skips the gates.

### The ticket gate (`cloz-ticket-check`)

`cloz-spawn` runs `scripts/ticket-check.sh` first, before budget, queue or panes. A ticket is valid only if it is a file `NN-*.md` under `.scratch/<feature>/issues/`, has a `Blocked by` line (every number on it is a ticket in the same folder, with no cycles) and at least one `- [ ]` checkbox, `.scratch/<feature>/spec.md` exists, the human approved spec and tickets (`cloz-phase approve`), and a `**Review:** no` line gives its reason. Otherwise exit **6** with one reason per line. It checks shape, not quality. It then refuses (also exit 6) a ticket whose blockers are not all DONE in `cloz-status`.

`cloz-ticket-check <file|dir>...` is the same check on its own (exit 0 or 6); run it right after `cloz-tickets`. One deliberate exception: `CLOZ_ANY_TICKET=1` skips it and prints a warning. `--force` does NOT skip it (it only skips budget and quota). Test: `tests/ticket-check.test.sh`.

Why it is code: Matt's originals of `cloz-spec`, `cloz-tickets` and others are human-only (`disable-model-invocation: true`), so the model skipped planning and wrote tickets by hand. `skills/cloz-plan` reads trimmed copies by path, and this gate refuses anything else.

Queue commands:

| Command | Does |
|---|---|
| `cloz-spawn --queue` (= `cloz-queue list`) | Lists queued spawns: id, profile, skill, project, reason |
| `cloz-spawn --drain` (= `cloz-queue drain`) | Launches queued spawns oldest first, stops at the first gate that still blocks; drops entries whose ticket file is gone |

While an orchestrator session is open, its project's queue drains by itself: after a worker ends and every 5 minutes, stopping at the first block. With every session closed nothing launches. `--drain` covers every project. An entry older than 24 h, or one that fails for another reason, stays queued and files one decision (`cloz-decide list`); the next drain carries out the answer. Details: [REFERENCE.md](REFERENCE.md#commands).

## Skills and health check

- **Cloz skills** (`skills/`; mechanical rules live in scripts and gates, extra detail in [ORCHESTRATE-REF.md](ORCHESTRATE-REF.md)): `cloz-orchestrate`, `cloz-plan`, `cloz-worker-report`, `cloz-tidy`, `cloz-tutorial`, `cloz-grill-to-learn`, `cloz-dream`.
- **Trimmed copies of Matt Pocock's human-only skills** (`disable-model-invocation: true`): `cloz-spec`, `cloz-tickets`, `cloz-implement`, `cloz-handoff`, `cloz-triage`, `cloz-wayfinder`. Hashes of the originals: `skills/UPSTREAM.sha`.
- **Callable originals** used as-is from `~/.agents/skills`: `grilling`, `domain-modeling`, `tdd`, `code-review`, `research`, `prototype`, `diagnosing-bugs`, `writing-for-agents`, `resolving-merge-conflicts`, `work-unit-commits`; plus `ponytail`, from its pi package. `install.sh` downloads the missing ones at the commits in `config/skills.lock`; a downloaded `grilling` gets `config/grilling.patch` (it asks with a form, not in prose).
- **Planning flow**: `/skill:cloz-plan` runs `cloz-grill-to-learn` (`grilling` + `domain-modeling`) → `cloz-spec` → `cloz-tickets` → `cloz-ticket-check`. Each step ends a turn with its artifact, the form opens after your reply, then `cloz-phase approve`. In the orchestrator the pi guard (`pi/extensions/guard.ts`) refuses `cloz-phase approve` until a form was answered.
- **`cloz-doctor [--full]`** checks the flow without a model (deps, links, skills, upstream drift, gates against fixtures, guard tests). Run it after `install.sh` or editing a skill; see [GATES.md](GATES.md).

## A second session in the same repo

The first `clozpi` works in your checkout. While it is open, another `clozpi` on the same repo starts in its own copy (it prints the path) and commits there after each answer, so nothing is left loose. It sees the same inbox, decisions and spend. Workers, `clozpi -p` and the package subcommands do not change.

- On opening, `clozpi` lists uncommitted work in any worktree and copies not pushed up. Nothing pending, nothing shown.
- Nothing reaches the base branch until you ask: `!cloz-session up` inside the copy (`cloz-session up <n>` from elsewhere). On a conflict, a file you have uncommitted, an untracked or ignored file it would overwrite, or a copy switched off its `session/<n>` branch (no auto commit there either) it does nothing and says why.
- A copy with nothing pending is reused; `cloz-session drop <n>` removes one.
- Limits: dependencies are shared with your checkout (installing in the copy changes yours); installed `cloz-*` commands still run your checkout's code; pi history is per folder.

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

**Expiry and STALE.** `list` and `pending` run `sweep` first (`--no-sweep` does not). After `expires_at`, `sweep` answers a `whenever` decision that has a default with that default. Other expired ones, and those whose worker reported DONE after asking or left its pane record with the agent gone, are marked `STALE` (`stale_reason` in the file). A `STALE` decision created 3 or more days ago is archived to `decisions/done/` as `unanswered` (no answer, no message), unless it has a default or no readable `created` date. `sweep` never decides `today`/`now` for you.

Round trip:

1. `cloz-decide list` shows open decisions.
2. The orchestrator reads them and asks you **one** form for all of them.
3. `cloz-decide answer <id> "<choice + reason>"` moves the file to `decisions/done/` and messages the worker.
4. A handled `BLOCKED` report closes the pane, so usually nobody is there to message: put the answer in the ticket and `cloz-spawn` the same id again.

### Steering a running worker

`cloz-send <id> "<msg>"` (or `/steer <id> <msg>` in clozpi) lands after the worker's current tool; `--after` waits for the end of its turn; `--now` aborts the running tool first (destructive). Details: [STEERING.md](STEERING.md).

Decisions of every project are stored together; `list` shows this repo's (`--project all` for every one).

### Orchestrator model per phase

On by default in the pi orchestrator (`pi/extensions/crew-inbox.ts`), only with herdr; workers are never affected.

- `claude-opus-5-6` (`CLOZ_MODEL_THINK`): your messages, FAIL, BLOCKED, dead workers, budget notices, filed decisions and the `/corte` summary (switched before it is written, even after a routine DONE; if not available, the cut goes on with the current model).
- `claude-sonnet-5-6` (`CLOZ_MODEL_ROUTINE`): DONE reports with nothing to decide, and queue lines with no decision filed.

A model outside the pair (your `/model` choice) is left alone, and a running turn is never downgraded. If the wanted model is not available the session keeps its model and says so once. Turn it off with `CLOZ_MODEL_SWITCH=0` or `/model-switch off`. Each switch is logged in `events.jsonl` as `model.switched` (time, from, to, trigger; no message text).

### Notice to delegate

The pi orchestrator gets a short notice asking it to delegate a separate block it has not started, and to finish the current task itself if it is nearly done or needs what it already read (`pi/extensions/delegate-notice.ts`). It never blocks and never starts a turn; workers and ordinary sessions never see it.

- 20 own tool calls in a row (read, search, run, edit; cloz commands and question forms do not count). Restarts when a worker is spawned or queued (`--queue`, `--help` and a drain that launches nothing do not count), or you write. `DELEGATE_AFTER` / `CLOZ_DELEGATE_AFTER`.
- Context at 80000 tokens or more, once until it falls below again. Unknown size never triggers it. `DELEGATE_CONTEXT` / `CLOZ_DELEGATE_CONTEXT`.

Set the limits in `~/.config/cloz/budget.conf` (the env var wins); 0 turns one off. Each notice is logged in `events.jsonl` as `delegate.notice` with `reason`, `n` and `delegated` (1 if a delegation followed within 5 tool calls).

## 5. Budget, quotas, queue, live usage

Every `cloz-spawn` checks these gates (exit codes in section 3). Config: `~/.config/cloz/budget.conf` (shell syntax). `install.sh` creates it from `config/budget.conf` when it is missing and never changes an existing one; without it every spawn is queued. The defaults (edit the quotas and `LIMIT` to taste):

```bash
WINDOW_HOURS=5 LIMIT=0 BLOCK_AT=0.9
W_haiku=1 W_sonnet=3 W_opus=15
K_in=1 K_cache_write=1.25 K_cache_read=0.1 K_out=5
BLOCK_PCT=90 BLOCK_PCT_7D=95 USAGE_MAX_AGE_MIN=30
MAX_SPAWN_HOUR=8 MAX_SPAWN_DAY=60 MAX_CONCURRENT=4
```

| Command | Shows / does | Gate |
|---|---|---|
| `cloz-budget [--check]` | Weighted token units over `WINDOW_HOURS` (5) from Claude Code logs and pi sessions, plus plan % | `--check` exits 3 at `BLOCK_AT` (0.9) of `LIMIT`, or plan 5h % >= `BLOCK_PCT` (90), or 7d % >= `BLOCK_PCT_7D` (95) |
| `cloz-usage-now` | Live plan % (5h, 7d) from Anthropic's undocumented usage endpoint, using the pi login token; cached 60 s | Feeds `cloz-budget`; if it fails, budget uses clozpi's `usage.json` when younger than `USAGE_MAX_AGE_MIN` (30) |
| `cloz-quota status\|check` | Spawns last hour / 24 h and workers alive | `check` exits 5 over `MAX_SPAWN_HOUR` (8), `MAX_SPAWN_DAY` (60) or `MAX_CONCURRENT` (4) |
| `cloz-queue list\|drain` | Spawns waiting for a gate (same as `cloz-spawn --queue` / `--drain`) | n/a |

- `W_*` weigh each model and `K_*` each token kind.
- `LIMIT=0` turns the units gate off (the line says `LIMIT off`): the real plan % is the gate.
- While workers run, `crew-inbox` re-checks every 150 s (`cloz-await`: every `CLOZ_USAGE_EVERY` s, default 150). If a limit is hit mid-run it warns and files one `now` decision (wait / stop-low / force). It never kills a worker.
- Override one spawn with `cloz-spawn --force ...`.
- Cost per feature: when a handled report takes a feature to `CLOZ_FEATURE_USD` (default 10, 0 = off) or more, `cloz-finish` files one `whenever` decision, once per feature: keep going, or stop launching tickets. It only informs; nothing is stopped or blocked.
- The plan % is account-wide; the weighted units are exact but only see this machine.

### `cloz-web`: inbox and wait graph

Read-only board per project: [REFERENCE.md](REFERENCE.md#cloz-web).

### `cloz-heartbeat`: silent workers

A worker that stops writing is not an error, so nothing else notices it. `cloz-heartbeat` (`scripts/heartbeat.sh`, no model) checks every live worker: the newest of its progress log (`cloz-progress`), its spawn time and its worktree edits/commits is the *signal*. No signal for `CLOZ_SILENT_MIN` minutes (default 20) → one `cloz-send` ping per silent window, at most `CLOZ_PING_MAX` (2); after that ONE `whenever` decision ("`<id>` silent for N min") and no more pings. Any new signal resets the count. It skips workers that already reported, are gone, or wait on a human or an agent, and it never kills or closes anything. State: `$CLOZ_DIR/heartbeat/<id>`. If the worker ends, its decision turns STALE (see §4).

Who runs it: the `crew-inbox` extension of the orchestrator, every 5 min while workers run (pings stay between script and worker; only the filed decision is pushed to the orchestrator, to keep its context small). With the orchestrator closed nothing runs it, unless you turn on this project's systemd user timer (installing Cloz never does; `cloz-start` says when it is off):
```bash
cloz-heartbeat on       # run inside the project repo; also: off, status
```

The timer does not inherit `CLOZ_HOME` or other `CLOZ_*` from your shell, so with a custom `CLOZ_HOME` it watches the default directory. Keep the default, or after `cloz-heartbeat on` run `systemctl --user edit cloz-heartbeat@.service` and add `[Service]` and `Environment=CLOZ_HOME=/your/dir`. That drop-in survives the next `on`, which overwrites the unit itself.

### `cloz-status`: the summary the human reads

`cloz-status [ISSUES_DIR]` prints the state of a feature in at most 3 lines. The orchestrator pastes it; it does not write its own summary. It is a **view**: it only reads existing state (and remembers the last summary for `--changed`).

```
Estado: 2/4 listos · 1 en curso (03) · 1 esperando (04) · 3.21 $
Necesito de ti: 1 decisión(es) abierta(s) (1 urgente); fallidos 02
Siguiente: esperar 03
```

| Line | Meaning | Shown when |
|---|---|---|
| `Estado:` | Done/total, a count and the ticket numbers per non-done state, then what the feature's workers have cost (`≥` when some run has no known cost, also one still running; nothing when none is known) | always |
| `Necesito de ti:` | Open decisions (urgent ones in brackets) and tickets in FAIL, BLOCKED, DEAD or QUEUED, or HELD with no fix in progress | only if something needs the human |
| `Siguiente:` | `lanzar <ready tickets>`, else `esperar <running>`, else `todo listo: /code-review, docs`, else `esperar review de <tickets>`, else "need your answer" | always |

Ticket states:

| State | How it is derived |
|---|---|
| `DONE` / `FAIL` / `BLOCKED` | `STATUS:` line of `$CLOZ_DIR/inbox/<id>.md`. `BLOCKED` also for a `DONE` blocked by policy or merge conflict, until merged |
| `REVIEW` | Reported `DONE`, not merged yet (`$CLOZ_DIR/review/<id>`): waiting for its review. Not counted as done, does not free dependents |
| `HELD` | Reported `DONE`, but `inbox/<id>-review.md` says `FAIL` or `BLOCKED` (for `NN`/`tNN` ids, only a review not older than the spawn), or the review of unmerged work died or was not launched. Unmerged work stays `HELD` until it is merged: by its approved fix, by answering `accept`, or `cloz-wt merge <id>`. Not counted as done, does not free dependents. It is `DONE` again when its fix ticket (`Fix-of:`, or a fix of that fix) is `DONE` with a `DONE` review, or you answer the decision of the failed review (the original's or the fix's) with an answer starting with `accept`; `fix`, `drop`, `obsolete`, free text and an archived or stale unanswered decision release nothing. `--detail` and `--json` (`held`) give the reason |
| `RUNNING` | Pane recorded in `$CLOZ_DIR/panes/<id>` and no report yet (a report without a valid `STATUS:` also counts as running) |
| `DEAD` | Pane recorded, herdr does not know the agent and the start grace passed (only checked inside herdr) |
| `QUEUED` | Waiting in `$S/queue/` for this project (budget or quota block) |
| `READY` | No worker yet and every blocker is `DONE` |
| `WAITING` | No worker yet and at least one blocker is not `DONE` |

How it knows the tickets: it reads `.scratch/<feature>/issues/NN-*.md` and the `**Blocked by:**` line that `cloz-tickets` writes (`None` = no blockers; two-digit numbers are the blockers). A worker belongs to a ticket when its task-id is the ticket file name without `.md` (preferred, any length), its number `NN`, or `tNN`. The short forms count only when `cloz-spawn` (or the queue) recorded that very ticket file for the id (`$CLOZ_DIR/tickets/<id>`) and the report is not older than that spawn; otherwise they are ignored, never deleted. Use one of those in `cloz-spawn`, otherwise the ticket shows as READY even while its worker runs.

Cost: the rows of `usage.jsonl` of this project and feature (fixes, reviews and relaunches included; the orchestrator is not), as `cost_usd` in `--json` (number or null). Test: `tests/cost.test.sh`.

Flags: `--detail` (one line per ticket with worker and blockers), `--json` (machine form), `--changed` (prints nothing if the summary equals the last one printed; remembers it in `$CLOZ_DIR/status.last`, so use it for polling and not for a manual look). The argument is a path or a feature name (`cloz-status app-roles-push`). With no argument: `$CLOZ_FEATURE`, else the only feature, else the **most recently touched** one (newest ticket file), and stderr says which was chosen and how to override it. `cloz-ticket-check` follows the same rule.

Re-spawning an id moves its old `inbox/<id>.md` to `$CLOZ_DIR/archive/<id>.<time>.md` (a refused, queued or failed spawn leaves it in place). Workers older than `tickets/<id>` are proven by `$CLOZ_DIR/wt/<id>.env` (same feature). Test: `tests/status.test.sh`.

## 6. After a reboot

Run `cloz-start`. It prints budget and quota, queued spawns, open decisions, the last journal lines, live agents, timers and reports waiting per project. It only renames the herdr tab. An orchestrator opened afterwards drains its project's queue; `cloz-spawn --drain` covers the rest.

## 7. Learning mode

`cloz-grill-to-learn` is the default grilling mode (`/skill:cloz-plan` and plain `grilling` both use it), so that **you** build judgment:

1. Before each form you see a map: goal, decided, now, left. The agent marks a decision as important if it is hard to undo, affects other people, data, money or security, or many others depend on it. It decides the rest and lists it for you to veto. You reason in depth through the 1-2 most important.
2. It explains the case and each option first, then asks about your context, not the technical answer. "No lo sé" is valid and gets a simpler example.
3. It then gives its recommendation and when it would be wrong; you say whether that applies to you.
4. Important decisions get a second look later, from another angle (never the same question again). At the end you see every decision and can reopen one.
5. You keep one rule of thumb per in-depth decision in `~/learning/records/NNNN-*.md` (personal, outside the repo), reused in later sessions.

In a hurry? Say so and that session uses the normal form.

## 8. Token rules

One skill and one ticket per worker. Reports 15 lines or fewer. Send paths, never pasted content. Anything mechanical is a script. Use the cheapest role that works.

## 9. Prompts and guards

**`rm` without confirmation (`CLOZ_RM_SAFE`).** clozpi's `guard` extension asks before destructive shell commands, except removals whose targets are all temporary or regenerable: under `/tmp`, `/var/tmp` or `/dev/shm` (never the directory itself), or under a directory named `node_modules`, `dist`, `build`, `.vite`, `.cache`, `coverage`, `__pycache__`, `test-results` or `playwright-report` (never `.cache` directly under your home: it holds downloaded models). A single plain `rm` also allows targets inside the current directory (never the directory itself). In a compound command (`&&`, `;`, `|`, several lines) the current directory does not count; a variable counts only if the same command assigns it from `mktemp` or a literal temporary path (never a variable already in the environment; `$D/x` only if the assignment surely runs). A relative target after a `cd` needs a literal `cd` path. It also asks when a compound command creates links or moves files, sources a file and targets a variable, or has a quoted or commented heredoc. It still asks for `..`, `~`, globs outside a temporary root, `eval`, `sh -c`, `xargs`, `find -delete`, git or database matches, and anything it does not understand (including the word `rm` in quotes or comments). Symlinks are resolved, so a link pointing outside is not safe. Set `CLOZ_RM_SAFE` (`:`-separated; absolute entry = root, otherwise a directory name) in the shell that starts clozpi, e.g. `export CLOZ_RM_SAFE=/tmp:node_modules:dist`. Setting it replaces the default list. Code: `pi/lib/safe-rm.ts`.

**The guard is not a sandbox.** It matches patterns: obfuscated commands get through, and so does a single plain `rm -rf` of anything inside the worktree, `.git` included. Do not run it on work you have not committed or cannot restore; use a container or VM if you need isolation. It can also refuse a harmless search that only quotes a denied command: reword it.

**Foreground `sleep` is blocked** in every pi session, workers included: `guard` refuses `sleep` of 30 s or more (it freezes the turn, so steering cannot land). Use `bg_run`, which notifies on completion. Shipped worker profiles do not have `bg_run`: run the command you are waiting for directly, or check in steps of `sleep 20`.

**Workers are never asked.** Their pane has a TUI but nobody watching, so whatever would open a confirmation is refused at once with the reason.

**Claude Code "external directory" prompt (`cloz-claude-dirs`).** That prompt comes from Claude Code, not pi: it appears when a claude worker touches a directory outside its cwd. `cloz-claude-dirs [settings.json]` (default `~/.claude/settings.json`) merges into `.permissions.additionalDirectories` the paths in `config/claude-dirs.json` and your own `~/.config/cloz/claude-dirs.json` (same format, a JSON list; `~` expands) plus every git repo directly under `$HOME`; anything else still prompts. It is idempotent and `install.sh` runs it, so to allow another directory add it to `~/.config/cloz/claude-dirs.json` and rerun `cloz-claude-dirs` (or `install.sh`); a new repo in `~` needs a rerun too.

**Text before a tool call** reaches clozpi only as the API's short summary, shown as normal text (`pi/extensions/narration.ts`); real reasoning stays hidden.

**Questions.** Type a question into a form instead of choosing and the agent answers it and waits for your reply (it is not an approval). `ask_user_question` prints the full questions, options and previews in the transcript, so you can read them after answering. Reports reach only the orchestrator pane that spawned the worker (`crew-inbox`); a worker spawned outside herdr (e.g. the dream timer) has no owner, so the first session that sees its report or dead pane claims it (`orchs/<id>.<mtime>.claim`) and the others skip it; see "Cross-project spawns" above.

## 10. Troubleshooting

See the table in [REFERENCE.md](REFERENCE.md#troubleshooting). Most common: not inside herdr (`HERDR_ENV` must be `1`) and command not found (run `~/cloz-crew/install.sh`).

## 11. Where state lives

Root is `${CLOZ_HOME:-~/.local/state/cloz}` (`$S`). Per-project dir `$CLOZ_DIR` = `$S/<project>-<hash>/`, where hash is a checksum of the repo path.

| Path | Written by | Holds | Lifetime |
|---|---|---|---|
| `$CLOZ_DIR/inbox/<id>.md` | worker | Its report | Kept; never deleted by the scripts (a re-spawn of the id moves it to `archive/`). `cloz-await` only reads it. `cloz-start` counts these |
| `$CLOZ_DIR/status.last` | `cloz-status --changed` | Checksum of the last summary printed | Overwritten |
| `$CLOZ_DIR/wt/<id>`, `wt/<id>.env` | `cloz-spawn` (via `cloz-wt new`) | The worker's worktree and its record | Until merged or dropped |
| `$CLOZ_DIR/review/<id>` | `cloz-finish` | A DONE not merged yet | Until merged or dropped |
| `$CLOZ_DIR/langgraph.db` | `cloz-finish` | Saved graph thread per ticket | Kept |
| `$CLOZ_DIR/meta/<id>.json` | `cloz-spawn` (via `usage-log start`) | Profile, skill, plan % at spawn | Kept |
| `$S/decisions/<id>.md` | `cloz-decide new` | Open decision | Until answered, superseded or swept |
| `$S/decisions/done/<id>.md` | `cloz-decide answer` / `sweep` / `--supersedes` | Answered, superseded or unanswered (archived) decision | Kept |
| `$S/queue/<ts>-<id>.json` | `cloz-spawn` (via `cloz-queue add`) | Blocked spawn request | Until launched (drain or by hand), removed by a decision, or dropped when its ticket is gone |
| `$S/spawns.jsonl` | `cloz-spawn` (via `cloz-quota record`) | One line per launched worker | Append-only; quotas read the last 24 h |
| `$S/usage-live.json` | `cloz-usage-now` | Cached live plan % | Overwritten, 60 s cache |
| `$S/usage.jsonl` | `cloz-finish` | Per-worker cost row | Append-only, one row per run; `CLOZ_USAGE_LOG` overrides the path |
| `$S/journal.md` | no script writes it | Read by `cloz-start` (last 15 lines) | n/a |

Not in `$S`: `~/.config/cloz/budget.conf` and `~/.config/cloz/profiles/` (your config), `~/.pi/agent/` (clozpi sessions, `auth.json`, `usage.json`).

Next: run `/skill:cloz-tutorial` to practice with safe commands, or `/skill:cloz-orchestrate <idea>` for the real thing.
