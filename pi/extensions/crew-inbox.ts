/**
 * Non-blocking worker results for the ORCHESTRATOR (idea from @melihmucuk/pi-crew, MIT: results return on their own,
 * no await/poll loop). Workers stay separate herdr panes; this extension only delivers what they report.
 *
 * Every few seconds it looks at the project's cloz state dir:
 *   - inbox/<id>.md that is new or changed  -> `finish.sh <id>` (prints report, Jira, usage, closes pane) -> pushed to the agent
 *   - panes/<id> with no report and no live agent -> `finish.sh --dead <id>` -> pushed
 *   - every 5 min while workers run: heartbeat.sh (ping silent workers, then one decision)
 *   - a non-empty cloz queue: `queue.sh drain --auto` after a worker ends and every 5 min (this project only; one line pushed)
 *   - on start and every 5 min: `finish.sh --orphans` (a review nobody runs is launched again, and what a killed finish
 *     left half done is ended)
 *   - every 150 s while workers run: budget-watch.sh (one urgent decision if over the limit, never kills a worker)
 *   - worker whose herdr status is `blocked`  -> one short message per blocked episode
 * The push is a steer message with triggerTurn (as pi-crew does): an idle orchestrator wakes up, a busy one gets it right after its current tool call, not at the end of the turn.
 * Model per phase (lib/model-phase.ts): DONE reports run on CLOZ_MODEL_ROUTINE (default claude-sonnet-5-6); your messages,
 * FAIL/BLOCKED/dead/budget/decisions and the /corte summary run on CLOZ_MODEL_THINK (default claude-opus-5-6). Only switches inside that pair; on by default, CLOZ_MODEL_SWITCH=0 or
 * /model-switch off = off. Each switch is logged as model.switched (emit.sh).
 * A merged DONE report gains one line suggesting `/corte` when the context reaches CLOZ_ROTATE_AT (default 80000).
 * `/corte` pauses delivery (event cloz:reports): the report in hand is finished, the rest wait on disk for the next session.
 * Only the orchestrator pane that spawned a worker (orchs/<id>) gets its report; if orchs/<id> is empty (spawned outside herdr), the first session to see its report or dead pane claims it. Workers (CLOZ_WORKER=1) and sessions outside a git repo or herdr do nothing. `cloz-await` still works as the blocking fallback.
 */
import { existsSync, readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { loadPrefs, prefs } from "../lib/prefs.ts";
import { clozLimit } from "../lib/cloz-limit.ts";
import { phaseFor, target, type Trigger } from "../lib/model-phase.ts";

const SCRIPTS = join(dirname(fileURLToPath(import.meta.url)), "..", "..", "scripts");
const TICK_MS = 4000;
const BUDGET_EVERY_MS = 150_000; // same cadence as cloz-await
const BEAT_EVERY_MS = 300_000; // heartbeat.sh: ping silent workers (its own windows decide who is silent)
const DRAIN_EVERY_MS = 300_000; // queued spawns, when no worker ends
const SPAWN_GRACE_MS = 90_000; // counted from the last touch of panes/<id>: spawn.sh refreshes it until the pane is ready, then starts the agent
const LIVENESS_EVERY = 3; // ticks between herdr liveness checks (cheaper than the inbox scan)

/** Context tokens from which a merged report suggests /corte. */
const rotateAt = (): number => clozLimit("CLOZ_ROTATE_AT", "ROTATE_AT", 80_000);

const mtime = (f: string): number => {
	try {
		return statSync(f).mtimeMs;
	} catch {
		return 0;
	}
};
const ls = (dir: string): string[] => {
	try {
		return readdirSync(dir);
	} catch {
		return [];
	}
};

/** cgroup/<id> (written by spawn.sh) holds the path of the worker scope's memory.events. */
const oomKillCount = (dir: string, id: string): number => {
	try {
		const events = readFileSync(readFileSync(join(dir, "cgroup", id), "utf8").trim(), "utf8");
		return Number(/^oom_kill (\d+)/m.exec(events)?.[1] ?? 0);
	} catch {
		return 0;
	}
};

/** herdr agent name of a task-id: cloz-spawn records it in agents/<id> (ids like "01-adapter-x" are not valid herdr names). Old ids: the id itself. */
const agentName = (dir: string, id: string): string => {
	try {
		return readFileSync(join(dir, "agents", id), "utf8").trim() || id;
	} catch {
		return id;
	}
};

/** orchs/<id> (written by spawn.sh): the orchestrator pane of the worker, empty if spawned outside herdr; undefined = no record (legacy). */
const owner = (dir: string, id: string): string | undefined => {
	try {
		return readFileSync(join(dir, "orchs", id), "utf8").trim();
	} catch {
		return undefined;
	}
};
/** Claim of an ownerless worker. Named after the mtime of orchs/<id>, so a respawn starts unclaimed. */
const claimFile = (dir: string, id: string): string => join(dir, "orchs", `${id}.${mtime(join(dir, "orchs", id))}.claim`);

/** Another pane spawned this worker, or claimed it: not ours to push. No record = legacy, ours. */
const foreign = (dir: string, id: string): boolean => {
	let o = owner(dir, id);
	if (o === "") {
		try {
			o = readFileSync(claimFile(dir, id), "utf8");
		} catch {
			return false; // unclaimed
		}
	}
	return !!o && !!process.env.HERDR_PANE_ID && o !== process.env.HERDR_PANE_ID;
};

/** Call right before delivering: false = another session took this ownerless worker first. */
const claim = (dir: string, id: string): boolean => {
	const pane = process.env.HERDR_PANE_ID;
	if (!pane || owner(dir, id) !== "") return true;
	const file = claimFile(dir, id);
	try {
		writeFileSync(file, pane, { flag: "wx" }); // atomic: one winner
		return true;
	} catch {
		return readFileSync(file, "utf8") === pane;
	}
};

export default function crewInbox(pi: ExtensionAPI): void {
	if (process.env.CLOZ_WORKER === "1" || process.env.HERDR_ENV !== "1") return;
	let timer: ReturnType<typeof setInterval> | undefined;
	let gen = 0; // bumps on shutdown: a scan still in flight must not touch the stale pi/ctx
	let paused = false;
	let scanning: Promise<void> | undefined;
	let draining: Promise<void> | undefined; // apart from the scan: launching workers must not hold back reports
	const unpause = pi.events.on("cloz:reports", (data) => {
		const e = data as { paused: boolean; idle?: Promise<void> };
		paused = e.paused;
		e.idle = Promise.resolve(scanning); // the report in hand; never a drain, which can take minutes
	});
	const pair = { think: process.env.CLOZ_MODEL_THINK || "claude-opus-5-6", routine: process.env.CLOZ_MODEL_ROUTINE || "claude-sonnet-5-6" };
	loadPrefs();
	const unavailable = new Set<string>(); // models already reported missing
	pi.registerCommand("model-switch", {
		description: "Toggle auto model per phase (Opus thinks, Sonnet on DONE): on | off | no arg = toggle",
		handler: async (args, ctx) => {
			const a = args.trim();
			prefs.modelSwitch = a === "on" ? true : a === "off" ? false : !prefs.modelSwitch; // this session; /customize saves it
			ctx.ui.notify(`model switch ${prefs.modelSwitch ? "ON" : "OFF"} (${pair.think} / ${pair.routine})`, "info");
		},
	});
	const switchModel = async (ctx: ExtensionContext, trigger: Trigger, text?: string) => {
		if (!prefs.modelSwitch || !ctx.model) return;
		const id = target(phaseFor(trigger, text), ctx.model.id, pair, ctx.isIdle());
		if (!id) return;
		const from = ctx.model.id;
		const m = ctx.modelRegistry.find(ctx.model.provider, id);
		// a throwing setModel must not drop the report being pushed
		if (m && (await pi.setModel(m).catch(() => false))) await pi.exec("bash", [join(SCRIPTS, "emit.sh"), "model.switched", `from=${from}`, `to=${id}`, `trigger=${trigger}`], { cwd: ctx.cwd, timeout: 5000 });
		else if (!unavailable.has(id)) {
			unavailable.add(id);
			ctx.ui.notify(`model switch: ${id} is not available, keeping ${from}`, "warning");
		}
	};
	// /corte: the summary is all the next session inherits, so the strong model writes it. A failed switch never stops the cut.
	const uncut = pi.events.on("cloz:cut", (data) => {
		const e = data as { ctx: ExtensionContext; done?: Promise<void> };
		e.done = switchModel(e.ctx, "cloz-corte").catch(() => undefined);
	});
	pi.on("input", async (event, ctx) => {
		if (event.source !== "extension") await switchModel(ctx, "human");
		return { action: "continue" as const };
	});

	pi.on("session_start", async (_event, ctx) => {
		if (timer) return;
		const probe = await pi.exec("bash", ["-c", `cd "$1" && unset CLOZ_ORCH_DIR && . "$2/lib.sh" >/dev/null 2>&1 && printf %s "$CLOZ_DIR"`, "_", ctx.cwd, SCRIPTS]);
		const dir = probe.code === 0 ? probe.stdout.trim() : "";
		if (!dir) return; // not a git repo: nothing to watch
		// name the herdr tab after the project so several orchestrators are told apart (best effort)
		void pi.exec("bash", ["-c", 'herdr tab rename "$HERDR_TAB_ID" "orchestrate-$(basename "$(git -C "$1" rev-parse --show-toplevel)")"', "_", ctx.cwd]).catch(() => undefined);
		process.env.CLOZ_ORCH_DIR = dir; // cross-project spawns from this session keep their state (and report) here
		process.env.CLOZ_PUSH = "1"; // children (cloz-await) see that reports are pushed and refuse to block
		const mine = ++gen;
		const blocked = new Set<string>();
		const oomKills = new Map<string, number>();
		// At startup a report with no panes/<id> is history (finish.sh closed it). One with a pane (still running, or not handled yet,
		// e.g. held back by /corte) goes to finish.sh, which prints nothing for a version it already handled.
		const seen = new Map<string, number>();
		const live = new Set(ls(join(dir, "panes")));
		for (const f of ls(join(dir, "inbox"))) if (f.endsWith(".md") && !live.has(f.slice(0, -3))) seen.set(f.slice(0, -3), mtime(join(dir, "inbox", f)));
		let tick = 0;
		let lastBudget = Date.now();
		let lastBeat = Date.now();
		let lastDrain = 0;
		let lastOrphans = 0;
		let orphansFailed = "";
		let ended = false; // a worker ended since the last drain
		let held = ""; // a drain that ended while paused: its line waits
		const queue = join(process.env.CLOZ_HOME || join(homedir(), ".local", "state", "cloz"), "queue");

		const push = async (customType: Trigger, text: string) => {
			if (mine !== gen) return;
			try {
				await switchModel(ctx, customType, text);
				if (mine !== gen) return;
				pi.sendMessage({ customType, content: text, display: true }, { triggerTurn: true, deliverAs: "steer" });
			} catch {
				// ctx went stale mid-await (session replaced/reloaded): drop; the new session rescans
			}
		};
		const cutNotice = (): string => {
			const at = rotateAt();
			const tokens = mine === gen ? ctx.getContextUsage()?.tokens : undefined; // stale ctx after a session switch
			return at > 0 && tokens != null && tokens >= at ? `\nContext is at ${tokens} tokens: suggest /corte to the human.` : "";
		};
		const finish = (...args: string[]) => pi.exec("bash", [join(SCRIPTS, "finish.sh"), ...args], { cwd: ctx.cwd,
			// above wt.sh's own limits, so it is not cut here first: it waits 2 x CLOZ_MERGE_TIMEOUT for the merge turn and gives each
			// git step one more; --orphans handles every pending report in one call
			timeout: 6 * 1000 * (Number(process.env.CLOZ_MERGE_TIMEOUT) || 300) });

		const scan = async () => {
			const inbox = ls(join(dir, "inbox")).filter((f) => f.endsWith(".md")).map((f) => f.slice(0, -3));
			for (const id of inbox) {
				if (paused) return;
				if (foreign(dir, id)) continue;
				const m = mtime(join(dir, "inbox", `${id}.md`));
				if (!m) continue; // archived by a respawn since the listing
				if (seen.get(id) === m) continue;
				seen.set(id, m);
				if (!claim(dir, id)) continue;
				// finish.sh drops the worktree when it merges: at the worker's DONE, or at its review's DONE
				// its own first: a ticket may be named "*-review" too; a review has no worktree
				const own = join(dir, "wt", `${id}.env`);
				const wtEnv = existsSync(own) ? own : join(dir, "wt", `${id.replace(/-review$/, "")}.env`);
				const hadWorktree = existsSync(wtEnv);
				const r = await finish(id);
				if (r.stdout.trim()) ended = true;
				if (r.code === 0 && r.stdout.trim()) {
					const merged = hadWorktree && !existsSync(wtEnv) && /^STATUS: *DONE/m.test(r.stdout) && !/^STATUS: *BLOCKED/m.test(r.stdout);
					await push("cloz-report", `Worker ${id} reported (pushed, no cloz-await needed):\n${r.stdout.trim()}${merged ? cutNotice() : ""}`);
				}
				// never swallow a failed finish: the pane stays open and nobody hears of the report
				else if (r.code !== 0) await push("cloz-report", `Worker ${id} reported but finish.sh failed (exit ${r.code}${r.killed ? ", timeout" : ""}): ${(r.stderr || r.stdout).trim().slice(0, 300)}\nRun: bash ${join(SCRIPTS, "finish.sh")} ${id}`);
			}
			if (paused) return;
			if (held) {
				const line = held;
				held = "";
				await push("cloz-queue", line);
			}
			if (paused) return;
			if (!draining && (ended || Date.now() - lastDrain >= DRAIN_EVERY_MS) && ls(queue).some((f) => f.endsWith(".json"))) {
				ended = false;
				lastDrain = Date.now();
				// no timeout: killing it between a launch and the entry's removal would launch that worker twice
				draining = pi.exec("bash", [join(SCRIPTS, "queue.sh"), "drain", "--auto"], { cwd: ctx.cwd })
					.then((d) => {
						const line = d.stdout.trim();
						if (paused) held = line;
						else if (line) return push("cloz-queue", line);
					})
					.catch(() => undefined)
					.finally(() => (draining = undefined));
			}
			if (tick++ % LIVENESS_EVERY !== 0) return;
			// a killed finish can leave a report or a worktree with nothing in review
			if (Date.now() - lastOrphans >= BEAT_EVERY_MS) {
				lastOrphans = Date.now();
				const o = await finish("--orphans"); // work in review that no reviewer will ever close
				const failed = o.code === 0 ? "" : `finish.sh --orphans failed (exit ${o.code}${o.killed ? ", timeout" : ""}): ${o.stderr.trim().slice(0, 300)}`;
				// a lasting failure is said once, not every 5 min
				const news = [o.stdout.trim(), failed === orphansFailed ? "" : failed].filter(Boolean).join("\n");
				orphansFailed = failed;
				if (news) await push("cloz-heartbeat", news);
			}
			for (const id of ls(join(dir, "panes"))) {
				if (foreign(dir, id)) continue;
				const n = oomKillCount(dir, id);
				if (n > (oomKills.get(id) ?? 0)) await push("cloz-blocked", `Worker ${id} hit its memory cap: the kernel killed ${n} of its processes (the worker may still be running). Do not let it rerun that command as is; tell it with cloz-send ${id}.`);
				oomKills.set(id, n);
			}
			if (Date.now() - lastBudget >= BUDGET_EVERY_MS && ls(join(dir, "panes")).length > 0) {
				lastBudget = Date.now();
				const b = await pi.exec("bash", [join(SCRIPTS, "budget-watch.sh")], { cwd: ctx.cwd, timeout: 30_000 });
				if (b.stdout.trim()) await push("cloz-budget", b.stdout.trim());
			}
			if (paused) return;
			if (Date.now() - lastBeat >= BEAT_EVERY_MS && ls(join(dir, "panes")).length > 0) {
				lastBeat = Date.now();
				const h = await pi.exec("bash", [join(SCRIPTS, "heartbeat.sh")], { cwd: ctx.cwd, timeout: 60_000 });
				// pings stay between script and worker; only the filed decision wakes the orchestrator (keeps its context small)
				const filed = h.stdout.split("\n").filter((l) => l.includes("decision filed")).join("\n");
				if (filed) await push("cloz-heartbeat", `${filed}\nSee cloz-decide list.`);
			}
			for (const id of ls(join(dir, "panes")).filter((p) => !inbox.includes(p) && !foreign(dir, p))) {
				if (paused) return;
				if (Date.now() - mtime(join(dir, "panes", id)) < SPAWN_GRACE_MS) continue;
				const name = agentName(dir, id);
				const g = await pi.exec("herdr", ["agent", "get", name], { timeout: 5000 });
				const status = g.code === 0 ? /"agent_status":"([a-z]*)"/.exec(g.stdout)?.[1] : undefined;
				if (!status) {
					if (!claim(dir, id)) continue;
					const r = await finish("--dead", id);
					if (!r.stdout.trim()) continue; // worker_gone says it is alive
					ended = true;
					await push("cloz-dead", r.stdout.trim());
				} else if (status === "blocked" && !blocked.has(id)) {
					blocked.add(id);
					await push("cloz-blocked", `Worker ${id} is BLOCKED (dialog or decision). Run cloz-decide list; if empty, herdr agent read ${name} --lines 30.`);
				} else if (status !== "blocked") blocked.delete(id);
			}
		};
		timer = setInterval(() => {
			if (!paused) scanning ??= scan().catch(() => undefined).finally(() => (scanning = undefined));
		}, TICK_MS);
		timer.unref?.();
	});

	pi.on("session_shutdown", async () => {
		gen++;
		unpause();
		uncut();
		if (timer) clearInterval(timer);
		timer = undefined;
	});
}
