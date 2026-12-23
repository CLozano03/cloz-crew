// Finding a worker's pi session: the one whose FIRST user message is the expanded skill prompt ("<skill...") and names
// inbox/<id>.md (not the orchestrator's, which only mentions it later). An id can be launched again: the newest run of
// this state dir wins (usage-log.sh picks it the same way).
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, join } from "node:path";

export interface Message { role?: string; content?: any }
export interface Session { path: string; messages: Message[]; unsure?: number } // unsure: that many runs, all included

const textOf = (content: any): string => (Array.isArray(content) ? content.map((c) => c?.text ?? "").join("") : String(content ?? ""));

function messageOf(line: string): Message | undefined {
	if (!line) return;
	try { return JSON.parse(line)?.message ?? undefined; } catch { return; } // a line still being written
}

export function findWorkerSession(id: string): Session | undefined {
	const dir = join(process.env.PI_CODING_AGENT_DIR || join(homedir(), ".pi/agent"), "sessions");
	if (!existsSync(dir)) return;
	const inbox = `inbox/${id}.md`;
	const found = spawnSync("grep", ["-rlF", "--", inbox, dir], { encoding: "utf8", maxBuffer: Infinity });
	const own = `${process.env.CLOZ_DIR}/${inbox}`;
	let runs: (Session & { own: boolean; stamp: string })[] = [];
	for (const path of (found.stdout ?? "").split("\n").filter(Boolean)) {
		const lines = readFileSync(path, "utf8").split("\n");
		// parse only up to the first user message: most files grep finds are not the worker's
		let first: Message | undefined;
		lines.find((l) => (first = messageOf(l))?.role === "user");
		const text = first?.role === "user" ? textOf(first.content) : "";
		if (!text.startsWith("<skill") || !text.includes(inbox)) continue;
		const stamp = /^\d{4}-\d\d-\d\dT[\d-]+Z/.exec(basename(path))?.[0] ?? ""; // pi names a session by its start time
		runs.push({ path, stamp, own: text.includes(own), messages: lines.map(messageOf).filter((m) => m !== undefined) });
	}
	if (runs.some((r) => r.own)) runs = runs.filter((r) => r.own);
	if (runs.every((r) => r.stamp)) {
		const newest = runs.map((r) => r.stamp).sort().at(-1);
		runs = runs.filter((r) => r.stamp === newest);
	}
	// grep: 1 = no match, anything higher = it could not search
	if (found.status !== 0 && found.status !== 1) throw new Error(`cannot search ${dir} for the worker session: ${found.stderr ?? found.error}`);
	if (runs.length > 1) return { path: runs[0].path, messages: runs.flatMap((r) => r.messages), unsure: runs.length };
	return runs[0];
}
