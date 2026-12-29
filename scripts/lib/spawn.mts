// cloz-spawn (usage in ../spawn.sh). Gates, profiles, worktrees, placement and the rest stay in their own commands.
import { spawn, spawnSync, type ChildProcess } from "node:child_process";
import { closeSync, existsSync, mkdirSync, openSync, readFileSync, readdirSync, realpathSync, renameSync, rmSync, statSync, utimesSync, writeFileSync } from "node:fs";
import { constants, homedir } from "node:os";
import { basename, dirname, join, resolve } from "node:path";
import { agentName, stateDir } from "./shared.mts";

const scripts = dirname(import.meta.dirname);
const env = process.env;
const HOME = env.HOME ?? homedir();

class Exit extends Error {
	code: number;
	constructor(message = "", code = 1) { super(message); this.code = code; }
}

const isFile = (path: string) => statSync(path, { throwIfNoEntry: false })?.isFile() ?? false;
const chomp = (text: string) => text.replace(/\n+$/, "");
const cat = (path: string) => { try { return chomp(readFileSync(path, "utf8")); } catch { return ""; } };
const words = (text: string) => text.split(/[ \t\n]+/).filter(Boolean);
const status = (code: number | null, signal: NodeJS.Signals | null) => code ?? 128 + constants.signals[signal!];
const sleep = (ms: number) => new Promise((done) => setTimeout(done, ms));
const say = (text: string) => process.stderr.write(`${text}\n`);
const record = (file: string, text: string) => { mkdirSync(dirname(file), { recursive: true }); writeFileSync(file, `${text}\n`); };
const touch = (file: string) => {
	const now = new Date();
	try { utimesSync(file, now, now); } catch { closeSync(openSync(file, "a")); }
};

type Stdio = "inherit" | "ignore" | "pipe" | 2;
/** A command that may be waited on for long: signals are handled meanwhile, and `running` is what they stop. */
let running: ChildProcess | undefined;
function run(command: string, args: string[], out: Stdio = "ignore", err: Stdio = "inherit"): Promise<{ code: number; out: string }> {
	return new Promise((done) => {
		const child = running = spawn(command, args, { stdio: ["inherit", out, err] });
		let text = "";
		child.stdout?.setEncoding("utf8").on("data", (d) => { text += d; });
		child.on("error", () => done({ code: 127, out: "" }));
		child.on("close", (code, signal) => done({ code: status(code, signal), out: chomp(text) }));
	});
}
/** As a plain command under `set -e`: its failure ends the launch with its exit code. */
async function must(command: string, args: string[], out: Stdio = "ignore", err: Stdio = "inherit"): Promise<void> {
	const { code } = await run(command, args, out, err);
	if (code !== 0) throw new Exit("", code);
}
function sync(command: string, args: string[], stdio: Stdio[] = ["inherit", "pipe", "inherit"]) {
	const r = spawnSync(command, args, { encoding: "utf8", stdio, maxBuffer: Infinity });
	return { code: r.error ? 127 : status(r.status, r.signal), out: chomp(r.stdout ?? ""), err: r.stderr ?? "" };
}
const script = (name: string) => join(scripts, name);
/** Words for the pane's shell, quoted by the shell itself (`printf %q`). */
const quote = (...values: string[]) => sync("bash", ["-c", 'printf "%q\\0" "$@"', "cloz-spawn", ...values]).out.split("\0").slice(0, -1);
const agentField = (json: string, key: string): unknown => { try { return JSON.parse(json).result.agent[key] ?? null; } catch { return undefined; } };

/** Undo for a launch in progress; set once there is a pane to close. */
let undo: (() => void) | undefined;
const rollback = () => { const u = undo; undo = undefined; u?.(); };
const SIGNALS = ["SIGINT", "SIGTERM", "SIGHUP"] as const;
function onSignal(signal: NodeJS.Signals): void {
	running?.kill(signal);
	rollback();
	for (const s of SIGNALS) process.removeAllListeners(s);
	process.kill(process.pid, signal);
}

/** lib.sh notify_human: a one-line marker and the ask_user_question payload. */
function notifyHuman(title: string, context: string, ...options: string[]): void {
	console.log(`NOTIFY HUMAN: ${title} -- ask_user_question NOW (not prose, no sleep loop)`);
	const payload = { questions: [{ question: `${title} — ${context}`, header: "Blocked", multiSelect: false,
		options: options.join("\n").split("\n").filter(Boolean).map((o) => ({ label: o.split(": ")[0], description: o })) }] };
	console.log(JSON.stringify(payload).replaceAll("\x7f", "\\u007f"));
}

/** A ticket starts only when every blocker is DONE, as cloz-status counts it (merged, no failed review pending). Exit 6. */
function blockersDone(ticket: string): void {
	const file = realpathSync(ticket);
	const r = sync(script("status.sh"), ["--json", dirname(file)]);
	if (r.code !== 0) throw new Exit(`could not check the blockers of ${ticket} (cloz-status exit ${r.code})`, 6);
	const all: { ticket: string; state: string; blocked_by: string[] }[] = JSON.parse(r.out).tickets;
	const mine = all.find((t) => t.ticket === basename(file, ".md"));
	const pending = all.filter((t) => mine?.blocked_by.includes(/^[0-9]*/.exec(t.ticket)![0]) && t.state !== "DONE");
	if (pending.length) throw new Exit(`${ticket}: blocked by ${pending.map((t) => `${t.ticket} (${t.state})`).join(", ")}; launch it when they are DONE. If one was finished without a worker, the human may allow CLOZ_ANY_TICKET=1`, 6);
}

/** Exit 3 budget, 5 quota. Blocked => queue it (exit 4), unless draining (CLOZ_NO_QUEUE). */
function gates(root: string, role: string, skill: string, id: string, ticket: string): void {
	const budget = sync(script("budget.sh"), ["--check"], ["inherit", "ignore", "pipe"]);
	const quota = budget.code === 0 ? sync(script("quota.sh"), ["check"], ["inherit", "ignore", "pipe"]) : undefined;
	const code = quota?.code ?? budget.code;
	if (code === 0) return;
	const why = chomp(budget.err + (quota?.err ?? "")).split("\n").at(-1)!;
	if (env.CLOZ_NO_QUEUE === "1") throw new Exit(why, code);
	const added = sync(script("queue.sh"), ["add", root, role, skill, id, ticket, why], ["inherit", "inherit", "inherit"]);
	if (added.code !== 0) throw new Exit("", added.code);
	const key = code === 3 ? "BLOCK_AT / BLOCK_PCT / BLOCK_PCT_7D" : "MAX_SPAWN_HOUR / MAX_SPAWN_DAY / MAX_CONCURRENT";
	notifyHuman(`Worker ${id} is QUEUED: ${why}`, `Spawn blocked by the ${code === 3 ? "budget" : "quota"} gate; an open orchestrator launches it when the gate allows.`,
		"wait: do other work, it starts by itself after a worker ends or the window resets",
		`raise: raise ${key} in ~/.config/cloz/budget.conf; it starts within 5 minutes`,
		`direct: skip the worker, delete ${env.CLOZ_HOME || `${HOME}/.local/state/cloz`}/queue/*-${id}.json and do the ticket directly`);
	throw new Exit("", 4);
}

/** Profile = model + tools + skills + flags. profiles/*.conf, overridden by ~/.config/cloz/profiles (edit with /profiles in clozpi). */
function profile(role: string) {
	const r = sync("bash", ["-c", 'exec "$@" 2>&1', "cloz-spawn", script("profiles.sh"), "resolve", role]);
	if (r.code === 3) throw new Exit(r.out); // invalid profile (e.g. unknown DENY name)
	if (r.code !== 0) {
		say(`unknown profile '${role}'. Available:`);
		sync(script("profiles.sh"), ["list"], ["inherit", 2, "inherit"]);
		throw new Exit();
	}
	const e = sync("bash", ["-c", 'set -eu; eval "$1"; printf "%s\\0" "$p_kind" "$p_args" "$p_skills" "$p_tools" "$p_deny"', "cloz-spawn", r.out]);
	if (e.code !== 0) throw new Exit("", e.code);
	const [kind, args, skills, tools, deny] = e.out.split("\0");
	return { kind, args, skills, tools, deny };
}

/** pi workers load only their skills, by path. Validated BEFORE creating a pane so a typo never leaves a dead pane. */
function skillFlags(skill: string, extra: string): string {
	const sdir = env.CLOZ_SKILLS_DIR || `${HOME}/.agents/skills`;
	if (sdir.includes(" ")) throw new Exit(`skills dir has spaces (${sdir}); set CLOZ_SKILLS_DIR to a path without spaces or CLOZ_ALL_SKILLS=1`);
	// ponytail lives in the pi package dir, not in ~/.agents/skills: fall back there (CLOZ_PKG_SKILLS_DIR overrides).
	const pdir = env.CLOZ_PKG_SKILLS_DIR || `${env.PI_CODING_AGENT_DIR || `${HOME}/.pi/agent`}/npm/node_modules/@dietrichgebert/ponytail/skills`;
	let flags = "";
	for (const n of [skill, "cloz-worker-report", ...words(extra)]) {
		const d = isFile(`${sdir}/${n}/SKILL.md`) ? sdir : pdir;
		// profile skills are mandatory: a missing one fails the spawn instead of silently starting a weaker worker
		if (!isFile(`${d}/${n}/SKILL.md`)) throw new Exit(`skill '${n}' not found at ${sdir}/${n}/SKILL.md or ${pdir}/${n} (CLOZ_ALL_SKILLS=1 to load every skill instead)`);
		if (!` ${flags} `.includes(` --skill ${d}/${n} `)) flags += ` --skill ${d}/${n}`;
	}
	return ` -ns${flags}`;
}

/** Launched by hand (--force, or after a limit was raised) while still queued: drop the entry, or a drain would launch it twice. */
function dequeue(id: string, root: string): void {
	const queue = `${env.CLOZ_HOME || `${HOME}/.local/state/cloz`}/queue`;
	let names: string[] = [];
	try { names = readdirSync(queue); } catch { return; }
	for (const name of names) {
		if (name.startsWith(".") || !name.endsWith(`-${id}.json`)) continue;
		try {
			const e = JSON.parse(readFileSync(`${queue}/${name}`, "utf8"));
			if (e.id === id && e.root === root) rmSync(`${queue}/${name}`, { force: true });
		} catch { /* a broken entry is not this one */ }
	}
}

/** The feature of a ticket file (.scratch/<feature>/issues/); "" for a brief or a skill file. */
const featureOf = (path: string) => /\/\.scratch\/([^/]+)\/(?:.*\/)?issues\//s.exec(path)?.[1] ?? "";

/** The worktree of <id>: its feature, and whether it still has work neither merged nor dropped. */
function worktreeOf(dir: string, id: string): { feature: string; alive: boolean } | undefined {
	if (!existsSync(`${dir}/wt/${id}.env`)) return;
	// merged = it has commits of its own, all in feat/<feature>, nothing uncommitted and no review pending
	const [feature, merged] = sync("bash", ["-c", '. "$1"; echo "$feature"; tip=$(git rev-parse -q --verify "$branch") && [ "$tip" != "$base" ] && git merge-base --is-ancestor "$tip" "feat/$feature" && changes=$(git -C "$path" status --porcelain) && [ -z "$changes" ] && [ ! -f "$2" ] && echo merged',
		"cloz-spawn", `${dir}/wt/${id}.env`, `${dir}/review/${id}`]).out.split("\n");
	return { feature, alive: merged !== "merged" };
}

/** State is keyed by the bare id: the other feature of this repo where it is queued, running or unmerged, else "". */
function aliveElsewhere(root: string, dir: string, id: string, feature: string): string {
	const found: string[] = [];
	const owner = cat(`${dir}/roots/${id}`);
	if (!owner || owner === root) {
		if (existsSync(`${dir}/panes/${id}`)) found.push(featureOf(cat(`${dir}/tickets/${id}`)));
		const wt = worktreeOf(dir, id);
		if (wt?.alive) found.push(wt.feature);
	}
	const queue = `${env.CLOZ_HOME || `${HOME}/.local/state/cloz`}/queue`;
	for (const name of existsSync(queue) ? readdirSync(queue) : []) {
		if (name.startsWith(".") || !name.endsWith(`-${id}.json`)) continue;
		try {
			const e = JSON.parse(readFileSync(`${queue}/${name}`, "utf8"));
			if (e.id === id && e.root === root) found.push(featureOf(e.ticket));
		} catch { /* a broken entry is not this one */ }
	}
	return found.find((f) => f && f !== feature) ?? "";
}

async function main(argv: string[]): Promise<void> {
	let force = false;
	if (argv[0] === "--force") { force = true; argv.shift(); }
	// --workspace <label>: run the worker in that existing herdr workspace (created if missing) instead of the repo's own.
	if (argv[0] === "--workspace") {
		if (!argv[1]) throw new Exit("cloz-spawn: --workspace needs a label");
		env.CLOZ_WORKSPACE = argv[1];
		argv.splice(0, 2);
	}

	const git = sync("git", ["rev-parse", "--show-toplevel"], ["inherit", "pipe", "pipe"]);
	if (git.code !== 0) { process.stderr.write(git.err); throw new Exit("", git.code); }
	const { root, dir } = stateDir();
	// as lib.sh leaves the environment for the commands below
	if (env.CLOZ_HOME && env.CLOZ_ORCH_DIR && !env.CLOZ_ORCH_DIR.startsWith(`${env.CLOZ_HOME}/`)) delete env.CLOZ_ORCH_DIR;
	if (env.CLOZ_DIR !== undefined) env.CLOZ_DIR = dir;

	const [role = "", skill = "", id = ""] = argv;
	let ticket = argv[3] ?? "", count = argv.length;
	// Gate 0 (before budget/queue/panes): a worker only runs a real /to-tickets ticket. Exit 6. Escape: CLOZ_ANY_TICKET=1.
	// The tidy profile works on the repo itself, not on a ticket: the ticket argument is optional and defaults to the skill file.
	if (role === "tidy" && count === 3) { ticket = `${env.CLOZ_SKILLS_DIR || `${HOME}/.agents/skills`}/${skill}/SKILL.md`; count = 4; }
	if (count < 4) throw new Exit("usage: cloz-spawn <profile> <skill> <task-id> <ticket-file>", 2);
	// explore takes a free-form brief (orchestrator research), not a ticket; research takes either.
	const brief = role === "tidy" || role === "explore" || (role === "research" && !featureOf(resolve(ticket)));
	if (!brief && sync(script("ticket-check.sh"), [ticket], ["inherit", 2, "inherit"]).code !== 0) throw new Exit("", 6);
	if (!brief && env.CLOZ_ANY_TICKET !== "1") blockersDone(ticket);
	// <task-id> may be the full ticket basename ("01-adapter-x"); herdr only accepts [a-z][a-z0-9_-]{0,31}, so derive the agent name.
	// Everything else (inbox, panes, Jira, status) keeps the task-id. cloz-send and cloz-decide map ids to names the same way.
	const agent = agentName(`${role}-${id}`, dir); // <profile>-<id>: the title says what kind of worker it is
	if (env.HERDR_ENV !== "1") throw new Exit("not inside herdr");
	// Ids are unique per spawner dir (cross-project spawns share it): a record of another project's run must not be mixed with this one.
	if (existsSync(`${dir}/inbox/${id}.md`) || existsSync(`${dir}/panes/${id}`)) {
		const owner = cat(`${dir}/roots/${id}`);
		if (owner !== root && (owner || env.CLOZ_ORCH_DIR))
			throw new Exit(`task id '${id}' already used in ${dir} by ${owner || "an unknown project"} (id collision): pick another id`);
	}
	let tk = ticket; // as `realpath`: only the last component may be missing
	try { tk = realpathSync(ticket); }
	catch { try { tk = join(realpathSync(dirname(ticket)), basename(ticket)); } catch { /* as given */ } }
	const other = featureOf(tk) && aliveElsewhere(root, dir, id, featureOf(tk));
	if (other) throw new Exit(`task id '${id}' is still alive in feature ${other} (not merged or discarded): pick another name for this ticket`);
	if (!force) gates(root, role, skill, id, ticket);
	const p = profile(role);
	const flags = p.kind === "pi" && env.CLOZ_ALL_SKILLS !== "1" ? skillFlags(skill, p.skills) : "";

	// Worktree per worker (scripts/wt.sh): a worker that can edit runs on its own branch of feat/<feature>, so the policy gate sees only ITS
	// diff. Feature = the ticket's .scratch/<feature>/ dir; no such ticket (tidy, explore, CLOZ_ANY_TICKET briefs) = the main checkout.
	const ro = `,${p.tools},`.includes(",edit,") ? "0" : "1"; // profile without the edit tool: guard limits its writes to notes/reports
	let wt = "", feature = env.feature ?? "";
	if ((p.kind !== "pi" || ro === "0") && env.CLOZ_NO_WT !== "1" && featureOf(tk)) {
		feature = featureOf(tk);
		ticket = tk; // .scratch is untracked: the worker reads it by absolute path
		// merged but left behind by another feature: wt.sh new would reuse it
		if ((worktreeOf(dir, id)?.feature ?? feature) !== feature) sync(script("wt.sh"), ["drop", id]);
		const made = sync(script("wt.sh"), ["new", feature, id]);
		if (made.code !== 0) throw new Exit(`could not create worktree for ${id}`);
		wt = made.out;
	}
	// No worktree: remember the tree as it is now so policy-check.sh does not blame the worker for earlier WIP.
	const base = `${dir}/base-${id}`;
	rmSync(base, { force: true });
	if (!wt && sync("bash", ["-c", 'cd "$2" || exit 1; . "$1" && snap_tree > "$3"', "cloz-spawn", script("lib.sh"), root, base], ["inherit", "ignore", "ignore"]).code !== 0)
		rmSync(base, { force: true });

	// From here a signal waits for the next command we await, by when the pane it must close is known.
	for (const s of SIGNALS) process.on(s, onSignal);
	// Placement (workspace per project, tab worker-<profile>, pane cap) is deterministic: scripts/place.sh.
	const placed = sync(script("place.sh"), [root, role, env.CLOZ_WORKSPACE ?? ""]);
	if (placed.code !== 0) throw new Exit(`could not place worker ${id} in herdr`);
	const pane = placed.out;

	// A previous run's report must never pass for this one's (it would close the live pane): archive it now that nothing can refuse
	// or queue the spawn; a failed spawn puts it back.
	const arch = `${dir}/archive/${id}.${BigInt(Date.now()) * 1000000n + process.hrtime.bigint() % 1000000n}`;
	const report = `${dir}/inbox/${id}.md`, done = `${dir}/done/${id}`;
	let ready = "";
	undo = () => {
		spawnSync("herdr", ["pane", "close", pane], { stdio: "ignore" });
		for (const f of [`${dir}/panes/${id}`, `${dir}/agents/${id}`, `${dir}/orchs/${id}`, ready]) if (f) rmSync(f, { force: true });
		for (const [from, to] of [[`${arch}.md`, report], [`${arch}.done`, done]]) if (existsSync(from) && !existsSync(to)) renameSync(from, to);
	};
	mkdirSync(`${dir}/archive`, { recursive: true });
	if (existsSync(report)) renameSync(report, `${arch}.md`);
	if (existsSync(done)) renameSync(done, `${arch}.done`);
	// Remember the pane (await closes it even when the agent is gone) and never leave a dead pane if the spawn fails.
	record(`${dir}/tickets/${id}`, tk); // proves whose a short id is (lib/agent-state.sh owns)
	mkdirSync(`${dir}/done`, { recursive: true });
	// The ticket may waive its review (same pattern in ticket-check.sh; never a fix). Read now: the worker can edit the ticket later.
	const text = cat(tk);
	if (/^\*\*Review:\*\* no \(.*[^\s)].*\)\s*$/m.test(text) && !/^Fix-of:/m.test(text)) record(`${dir}/waived/${id}`, tk);
	else rmSync(`${dir}/waived/${id}`, { force: true });
	record(`${dir}/roots/${id}`, root);
	record(`${dir}/panes/${id}`, pane);
	record(`${dir}/agents/${id}`, agent);
	record(`${dir}/orchs/${id}`, env.HERDR_PANE_ID ?? ""); // orchestrator pane: only its crew-inbox gets the report
	let args = p.args;
	if (p.kind === "claude") args += ` --add-dir ${dir}`; // let claude write outside the repo
	args += `${flags} ${env.CLOZ_AGENT_ARGS ?? ""}`; // optional per-spawn extra CLI args, e.g. CLOZ_AGENT_ARGS="--permission-mode acceptEdits"
	let slash = `/${skill}`, how = "/cloz-worker-report";

	// Memory cap: the pane shell moves into its own scope, so a runaway process dies alone instead of exhausting WSL and taking every
	// session down with it. crew-inbox reads the recorded memory.events and tells the orchestrator. No user systemd = no cap.
	mkdirSync(`${dir}/cgroup`, { recursive: true });
	rmSync(`${dir}/cgroup/${id}`, { force: true });
	const paneRun = (line: string) => must("herdr", ["pane", "run", pane, line]);
	const [mem, cgroup] = quote(env.CLOZ_WORKER_MEM || "8G", `${dir}/cgroup/${id}`);
	const cap = `systemd-run --user --scope -q --unit=cloz-w-${agent}-$$ -p MemoryMax=${mem} -p MemorySwapMax=0 -p OOMPolicy=continue`;
	await paneRun(`systemd-run --user --scope -q true 2>/dev/null && exec ${cap} -- "$SHELL"`);
	await paneRun(`sed -n 's|^0::\\(.*/cloz-w-.*\\)|/sys/fs/cgroup\\1/memory.events|p' /proc/self/cgroup > ${cgroup}`);
	if (wt) await paneRun(`cd ${quote(wt)[0]}`);
	if (p.kind === "pi") {
		// Ready signal: outside panes/ (every file there is a worker) and unique per spawn, so an earlier run's touch never counts.
		mkdirSync(`${dir}/ready`, { recursive: true });
		ready = `${dir}/ready/${id}.${process.pid}`;
		rmSync(ready, { force: true });
		// herdr starts the `pi` found on PATH: make this pane's shell resolve it to the cloz-pi runtime and config (see clozpi --print-env).
		const [qro, deny, worker, qdir, clozpiHome, signal] = quote(ro, p.deny, agent, dir, env.CLOZPI_HOME ?? "", ready);
		await paneRun(`export CLOZ_WORKER=1 CLOZ_READONLY=${qro} CLOZ_DENY=${deny} CLOZ_WORKER_ID=${worker} CLOZ_DIR=${qdir}; ` +
			(env.CLOZPI_HOME ? `export CLOZPI_HOME=${clozpiHome}; ` : "") + `cloz_env=$(clozpi --print-env) && eval "$cloz_env" && touch ${signal}`);
		// wait for the pane shell to finish the exports (instead of a blind sleep 1): else agent start would run the wrong `pi`
		// 30 s: a slow shell start (rc files, version managers, clozpi --print-env) passes the old 5 s; only a broken pane waits it out.
		// Capped below the start grace (lib/agent-state.sh): no agent exists yet, so a longer wait would get a live spawn declared dead.
		let max = Math.trunc(Number(env.CLOZ_DEAD_GRACE || 90) || 0) - 30;
		if (max < 1) max = 30; // a grace of 30 or less leaves no room below it: wait anyway, the touch below keeps the spawn alive
		const asked = Number(env.CLOZ_READY_TIMEOUT || 30);
		const wait = Number.isInteger(asked) && asked <= max ? asked : max;
		for (let i = 1; i <= wait * 10 && !existsSync(ready); i++) {
			if (i % 10 === 0) touch(`${dir}/panes/${id}`);
			await sleep(100);
		}
		if (!existsSync(ready))
			throw new Exit(`worker ${id} not spawned: pane ${pane} not ready after ${wait}s (shell slow or 'clozpi --print-env' failed; CLOZ_READY_TIMEOUT=<s> to wait longer, max ${max}s)`);
		rmSync(ready, { force: true });
		touch(`${dir}/panes/${id}`); // restart the start grace: agent start still has to happen
		slash = `/skill:${skill}`; how = "/skill:cloz-worker-report"; // pi exposes skills as /skill:<name>
	}
	// A previous run of this id leaves a `done` agent with the same name (herdr has no agent close): free the name by renaming it, else wait never sees idle.
	if ((await run("herdr", ["agent", "get", agent], "ignore", "ignore")).code === 0)
		await must("herdr", ["agent", "rename", agent, `old${Math.floor(Date.now() / 1000)}`], "ignore", "ignore");
	// startup may report blocked
	const started = await run("bash", ["-c", 'exec "$@" 2>&1', "cloz-spawn", "herdr", "agent", "start", agent, "--kind", p.kind, "--pane", pane, "--", ...words(args)], "pipe");
	if ((await run("herdr", ["agent", "wait", agent, "--until", "idle", "--timeout", "60000"])).code !== 0)
		throw new Exit(`worker ${id} (agent ${agent}) did not become idle in 60s. start output: ${started.out}`);
	// pi reports idle while its startup (update notices, extensions) still swallows input: wait for interactive_ready, send the prompt and confirm
	// the agent started working (else the prompt was lost: resend, up to 3 times).
	const get = async () => (await run("herdr", ["agent", "get", agent], "pipe", "ignore")).out;
	for (let i = 0; i < 100 && String(agentField(await get(), "interactive_ready")) !== "true"; i++) await sleep(100);
	const msg = `${slash} ${p.skills ? `Also apply these skills: ${p.skills}. ` : ""}Read ${ticket}. When done, write ${report} per ${how} (need a human decision? see ${how}). Be terse.`;
	let working = false;
	for (let attempt = 1; attempt <= 3 && !working; attempt++) {
		await must("herdr", ["agent", "prompt", agent, msg]);
		for (let i = 0; i < 100 && !working; i++) {
			working = agentField(await get(), "agent_status") !== "idle";
			if (!working) await sleep(100);
		}
	}
	if (!working) throw new Exit(`worker ${id} (agent ${agent}) never started working after 3 prompts`);
	await run(script("quota.sh"), ["record", agent, role], "inherit", "ignore");
	await run(script("usage-log.sh"), ["start", id, role, skill, p.kind], "inherit", "ignore"); // usage dataset (never blocks a spawn)
	await run(script("jira.sh"), ["move", id, "start", `cloz: worker ${role}/${skill} started`], "ignore", "ignore"); // Jira mirror (no-op unless CLOZ_JIRA_PROJECT)
	undo = undefined;
	dequeue(id, root);
	const model = /^[^]*--model ([^ \n]*)/.exec(p.args)?.[1] ?? "";
	const branch = wt ? sync("git", ["-C", wt, "rev-parse", "--abbrev-ref", "HEAD"], ["inherit", "pipe", "ignore"]).out : "";
	sync(script("emit.sh"), ["worker.started", `id=${id}`, `agent=${agent}`, `profile=${role}`, `skill=${skill}`, `kind=${p.kind}`, `model=${model}`,
		`ticket=${ticket}`, `feature=${feature}`, `worktree=${wt}`, `branch=${branch}`, `pane=${pane}`,
		...(featureOf(tk).startsWith("small-") ? ["path=small"] : [])], ["inherit", "inherit", "inherit"]); // dashboard event log (best effort)
	console.log(`${id} ${pane}`);
}

process.stdout.on("error", () => {}); // a reader like `head -1` may close the pipe early: the launch goes on
try { await main(process.argv.slice(2)); }
catch (e) {
	rollback();
	const { message } = e as Error;
	if (message) say(message);
	process.exitCode = e instanceof Exit ? e.code : 1;
}
