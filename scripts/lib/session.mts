// Finding a worker's pi session: the one whose FIRST user message is the expanded skill prompt ("<skill...") and names
// inbox/<id>.md (not the orchestrator's, which only mentions it later).
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

export interface Message { role?: string; content?: any }
export interface Session { path: string; messages: Message[] }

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
	for (const path of (found.stdout ?? "").split("\n").filter(Boolean)) {
		const lines = readFileSync(path, "utf8").split("\n");
		// parse only up to the first user message: most files grep finds are not the worker's
		let first: Message | undefined;
		lines.find((l) => (first = messageOf(l))?.role === "user");
		const text = first?.role === "user" ? textOf(first.content) : "";
		if (text.startsWith("<skill") && text.includes(inbox)) return { path, messages: lines.map(messageOf).filter((m) => m !== undefined) };
	}
	// grep: 1 = no match, anything higher = it could not search
	if (found.status !== 0 && found.status !== 1) throw new Error(`cannot search ${dir} for the worker session: ${found.stderr ?? found.error}`);
}
