// cloz-queue (usage in ../queue.sh). Spawning, finishing, events and decisions stay in their own commands.
import { spawnSync } from "node:child_process";
import { closeSync, mkdirSync, readFileSync, readdirSync, realpathSync, renameSync, rmSync, statSync, writeFileSync } from "node:fs";
import { constants, homedir } from "node:os";
import { basename, dirname, join } from "node:path";
import { stateDir } from "./shared.mts";
import { flock, localeSort } from "./state.mts";

const scripts = dirname(import.meta.dirname);
const Q = `${process.env.CLOZ_HOME || `${process.env.HOME ?? homedir()}/.local/state/cloz`}/queue`;
const parent = process.ppid; // whoever launched us: for an auto drain, the orchestrator

class Exit extends Error {
	code: number;
	constructor(message: string, code = 1) { super(message); this.code = code; }
}

type Entry = Record<string, unknown>;

/** An entry file; a blank one has no fields. A broken one ends the command, as jq did (exit 5). */
function entry(f: string): Entry {
	const text = readFileSync(f, "utf8");
	if (!text.trim()) return {};
	try {
		const e = JSON.parse(text);
		if (e && typeof e === "object" && !Array.isArray(e)) return e;
	} catch { /* said below */ }
	throw new Exit(`cloz-queue: broken queue entry ${f}`, 5);
}
/** `jq -r .key`; `or` is `jq -r '.key // empty'`. */
const raw = (e: Entry, key: string): string => {
	if (Object.keys(e).length === 0) return "";
	const v = e[key] ?? null;
	return (typeof v === "string" ? v : JSON.stringify(v)).replace(/\n+$/, "");
};
const or = (e: Entry, key: string) => (e[key] === undefined || e[key] === null || e[key] === false ? "" : raw(e, key));
// jq escapes DEL, JSON.stringify does not
const line = (e: Entry) => `${JSON.stringify(e).replaceAll("\x7f", "\\u007f")}\n`;

const isFile = (path: string) => statSync(path, { throwIfNoEntry: false })?.isFile() ?? false;
const now = () => Math.floor(Date.now() / 1000);
const firstBytes = (text: string, n: number) => Buffer.from(text).subarray(0, n).toString(); // as `cut -c`
const lastLine = (text: string) => text.split("\n").at(-1)!;

function entries(): string[] {
	const names = readdirSync(Q).filter((n) => n.endsWith(".json") && !n.startsWith("."));
	return localeSort(names).map((n) => `${Q}/${n}`);
}

/** Run a command in `cwd` with both outputs interleaved, as `out=$(cd cwd && cmd 2>&1)`. */
function run(cwd: string, env: Record<string, string>, command: string, args: string[]): { out: string; status: number } {
	const r = spawnSync("bash", ["-c", 'exec 2>&1; cd -- "$1" || exit 1; shift; exec "$@"', "cloz-queue", cwd, command, ...args],
		{ encoding: "utf8", stdio: ["inherit", "pipe", "inherit"], env: { ...process.env, ...env }, maxBuffer: Infinity });
	if (r.error) throw r.error;
	return { out: r.stdout.replace(/\n+$/, ""), status: r.status ?? 128 + constants.signals[r.signal!] };
}

function add([root, role, skill, id, ticketArg, reason]: string[]): void {
	if (reason === undefined || !ticketArg) throw new Exit("usage: cloz-queue add <root> <role> <skill> <id> <ticket> <reason>");
	// as `readlink -f`: only the last component may be missing
	let ticket: string;
	try { ticket = realpathSync(ticketArg); }
	catch { ticket = join(realpathSync(dirname(ticketArg)), basename(ticketArg)); }
	for (const f of entries()) {
		let e: Entry;
		try { if (!isFile(f)) continue; e = entry(f); } catch { continue; } // a broken entry is nobody's duplicate
		if (raw(e, "id") === id && raw(e, "root") === root) return console.log(`already queued: ${id}`);
	}
	const { dir } = stateDir(); // the queuer's state dir: its orchestrator launches it and gets the report
	const tmp = `${Q}/.${id}.tmp`;
	writeFileSync(tmp, line({ t: now(), dir, root, role, skill, id, ticket, reason, any: process.env.CLOZ_ANY_TICKET || "0" }));
	renameSync(tmp, `${Q}/${now()}-${id}.json`); // atomic: a drain never reads half an entry
	const emit = spawnSync(join(scripts, "emit.sh"), ["worker.queued", `project=${root}`, `id=${id}`, `profile=${role}`, `skill=${skill}`, `reason=${reason}`], { stdio: "inherit" });
	if (emit.status !== 0) throw new Exit("", emit.status ?? 1);
	console.log(`QUEUED ${id} (${reason}). An open orchestrator launches it when the gates allow; or: cloz-spawn --drain`);
}

function list(): void {
	const files = entries();
	if (files.length === 0) return console.log("queue empty");
	let rows = "", broken: unknown;
	try {
		for (const f of files) {
			const e = entry(f);
			if (Object.keys(e).length) rows += `${[raw(e, "id"), raw(e, "role"), raw(e, "skill"), raw(e, "root").split("/").at(-1), raw(e, "reason")].join("\t")}\n`;
		}
	} catch (err) { broken = err; } // the rows before it are still shown
	process.stdout.write(spawnSync("column", ["-t", "-s", "\t"], { input: rows, encoding: "utf8", maxBuffer: Infinity }).stdout);
	if (broken) throw broken;
}

function drain(auto: boolean): void {
	let mine = "", mydir = "";
	if (auto) {
		const git = spawnSync("git", ["rev-parse", "--show-toplevel"], { encoding: "utf8", stdio: ["ignore", "pipe", "inherit"] });
		if (git.status !== 0) throw new Exit("", git.status ?? 1);
		mine = git.stdout.replace(/\n+$/, "");
		mydir = stateDir().dir;
	}
	flock(`${Q}/.lock`); // one drain at a time: an entry is launched once. Held until exit, never inherited.
	let n = 0;
	const launched: string[] = [], filed: string[] = [], old: string[] = [], gone: string[] = [];
	const say = (text: string) => { if (!auto) console.log(text); };

	for (const f of entries()) {
		if (auto) { try { process.kill(parent, 0); } catch { break; } } // the orchestrator closed while we were launching
		if (!isFile(f)) continue;
		let e = entry(f);
		const id = raw(e, "id"), root = raw(e, "root"), dir = or(e, "dir");
		if (auto && (dir ? dir !== mydir : root !== mine)) continue;
		let project = basename(root); // where its human looks
		if (dir) project = dir.slice(dir.lastIndexOf("/") + 1).replace(/-[^-]*$/, "");
		if (!isFile(raw(e, "ticket"))) {
			say(`drop ${id}: ticket file is gone`);
			rmSync(f, { force: true });
			gone.push(id);
			continue;
		}
		const edit = (change: (e: Entry) => void) => {
			e = entry(f);
			change(e);
			writeFileSync(`${f}.tmp`, line(e));
			renameSync(`${f}.tmp`, f);
		};
		// file one decision for this entry and remember it under `key`
		const ask = (key: string, title: string, yes: string) => {
			const t = new Date(Number(e.t) * 1000);
			const p = (v: number) => String(v).padStart(2, "0");
			const queuedAt = `${t.getFullYear()}-${p(t.getMonth() + 1)}-${p(t.getDate())} ${p(t.getHours())}:${p(t.getMinutes())}`;
			const r = spawnSync(join(scripts, "decide.sh"), ["new", "--from", "queue", "--worker", "none", "--urgency", "now", "--project", project, "--title", title,
				"--ctx", `${raw(e, "role")}/${raw(e, "skill")} in ${raw(e, "root")}, queued ${queuedAt}. Ticket: ${raw(e, "ticket")}`,
				"--opt", yes, "--opt", "remove: delete it from the queue"], { encoding: "utf8", stdio: ["inherit", "pipe", "ignore"] });
			if (r.status !== 0) return;
			const decision = lastLine(r.stdout.replace(/\n+$/, ""));
			edit((e) => { e[key] = decision; });
			filed.push(id);
		};
		const LAUNCH = "launch: start it now", RETRY = "retry: try to launch it again";

		for (const k of ["age", "fail"]) { // carry out an answered decision
			const d = or(e, `${k}_dec`), answered = `${Q}/../decisions/done/${d}.md`;
			if (!d || !isFile(answered)) continue;
			const answer = readFileSync(answered, "utf8").split("\n").findLast((l) => l.startsWith("answer:"))?.replace(/^answer: */, "") ?? "";
			const lower = answer.toLowerCase();
			if (lower.startsWith("remove")) {
				// a removed review or automatic fix must not leave its ticket "in review" or held in silence
				const ticket = raw(e, "ticket");
				let call: { orch: string; args: string[] } | undefined;
				if (/-review [^]*\/briefs\/[^]*-review\.md$/.test(`${id} ${ticket}`)) {
					const orch = ticket.slice(0, ticket.lastIndexOf("/briefs/"));
					if (isFile(`${orch}/review/${id.replace(/-review$/, "")}`)) call = { orch, args: ["--nolaunch", id, `its queued review was removed (decision ${d})`] };
				} else if (dir && isFile(`${dir}/fixof/${id}`)) call = { orch: dir, args: ["--nofix", id, `Its queued fix ${id} was removed (decision ${d})`] };
				if (call) {
					const r = run(root, { CLOZ_ORCH_DIR: call.orch }, join(scripts, "finish.sh"), call.args);
					if (r.status !== 0) { say(r.out); break; }
					filed.push(id);
				}
				say(`removed ${id} (decision ${d})`);
				rmSync(f, { force: true });
				break;
			}
			if (lower.startsWith("launch") || lower.startsWith("retry")) {
				edit((e) => { delete e[`${k}_dec`]; if (k === "age") e.age_ok = true; });
			} else if (answer) ask(`${k}_dec`, `Queued ${id}: answer "${firstBytes(answer, 60)}" is not an option. Which one?`, k === "age" ? LAUNCH : RETRY);
		}
		if (!isFile(f)) continue;
		// graph engine: a drain killed after a launch left the entry; the worker's pane or report, newer than it, says it ran
		const since = (p: string) => isFile(p) && statSync(p).mtimeMs >= Number(e.t) * 1000;
		if (process.env.CLOZ_TEST_ENGINE === "graph" && dir && isFile(`${dir}/roots/${id}`) && readFileSync(`${dir}/roots/${id}`, "utf8").trim() === root
			&& (since(`${dir}/panes/${id}`) || since(`${dir}/inbox/${id}.md`))) {
			say(`already launched ${id}`);
			rmSync(f, { force: true });
			continue;
		}
		if (raw(e, "age_ok") !== "true" && now() - Number(e.t) > 86400) {
			if (!or(e, "age_dec")) ask("age_dec", `Queued ${id} is older than 24 h: launch or remove?`, LAUNCH);
			old.push(id);
			continue;
		}
		const failed = or(e, "fail_dec");
		if (auto && failed) continue; // waits for its answer: no retry loop
		let any = or(e, "any");
		const ticket = raw(e, "ticket");
		// finish.sh's review brief is not a .scratch ticket
		const review = /-review [^]*\/briefs\/[^]*-review\.md$/.test(`${id} ${ticket}`);
		const key = id.replace(/-review$/, ""), orch = ticket.slice(0, ticket.lastIndexOf("/briefs/"));
		let taskLock: number | undefined;
		if (review) {
			any = "1";
			// finish.sh launches and drops queued reviews under its task lock: hold it, so a review is never launched twice
			mkdirSync(`${orch}/locks`, { recursive: true });
			taskLock = flock(`${orch}/locks/${key}`);
		}
		try {
			if (!isFile(f)) continue;
			const env: Record<string, string> = { CLOZ_NO_QUEUE: "1", CLOZ_ANY_TICKET: any || process.env.CLOZ_ANY_TICKET || "0" };
			if (dir) env.CLOZ_ORCH_DIR = dir;
			const spawn = run(root, env, process.env.CLOZ_SPAWN_CMD || join(scripts, "spawn.sh"), [raw(e, "role"), raw(e, "skill"), id, ticket]);
			if (spawn.status === 0) {
				rmSync(f, { force: true });
				n++;
				launched.push(id);
				say(`launched ${id}`);
				continue;
			}
			if (spawn.status === 3 || spawn.status === 5) { say(`stop: still blocked (${lastLine(spawn.out)})`); break; }
			say(`failed ${id} (kept in queue): ${lastLine(spawn.out)}`);
			// a review nobody launches would hold its work in silence: finish.sh asks the human, and it leaves the queue once asked
			if (review) {
				const r = run(root, { CLOZ_FINISH_LOCK: key, CLOZ_ORCH_DIR: orch }, join(scripts, "finish.sh"), ["--nolaunch", id, String(spawn.status)]);
				if (r.status === 0) {
					rmSync(f, { force: true });
					filed.push(id);
					say(`decision filed for ${id}, removed from the queue (cloz-decide list)`);
				} else say(r.out);
			} else if (!failed) ask("fail_dec", `Queued ${id} failed to launch: ${firstBytes(lastLine(spawn.out), 150)}`, RETRY);
		} finally { if (taskLock !== undefined) closeSync(taskLock); }
	}

	const names = (ids: string[]) => ids.join(",").replaceAll(",", ", ");
	if (!auto) {
		if (old.length) console.log(`skipped (older than 24 h, see cloz-decide list): ${names(old)}`);
		return console.log(`drained ${n}`);
	}
	const parts = [
		...(launched.length ? [`launched ${names(launched)}`] : []),
		...(filed.length ? [`decision filed for ${names(filed)} (cloz-decide list)`] : []),
		...(gone.length ? [`dropped ${names(gone)} (ticket file is gone)`] : []),
	];
	if (parts.length) console.log(`Queue: ${parts.join("; ")}`);
}

function main([cmd, ...argv]: string[]): void {
	mkdirSync(Q, { recursive: true });
	switch (cmd || "list") {
		case "add": return add(argv);
		case "list": return list();
		case "drain": return drain(argv[0] === "--auto");
		default: throw new Exit("usage: cloz-queue add|list|drain [--auto]", 2);
	}
}

process.stdout.on("error", () => process.exit()); // a reader like `head -1` may close the pipe early
try { main(process.argv.slice(2)); }
catch (e) {
	const { message } = e as Error;
	if (message) process.stderr.write(`${message}\n`);
	process.exitCode = e instanceof Exit ? e.code : 1;
}
