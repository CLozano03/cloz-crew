// What TypeScript commands share with the shell scripts that remain. Each function has a shell twin, named on it;
// tests/shared-ts.test.sh compares them, so change both together.
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, readdirSync, statSync } from "node:fs";
import { homedir } from "node:os";
import { basename, join } from "node:path";

export const isFile = (path: string) => statSync(path, { throwIfNoEntry: false })?.isFile() ?? false;
/** As `$(cat file)`: "" when unreadable, trailing newlines dropped. */
export const cat = (path: string): string => { try { return readFileSync(path, "utf8").replace(/\n+$/, ""); } catch { return ""; } };
/** `cksum` of some content: "<crc> <bytes>". */
export const checksum = (content: string | Buffer): string => spawnSync("cksum", { input: content, encoding: "utf8" }).stdout.trim();
const cksum = (text: string): string => checksum(text).split(" ")[0];

/** lib.sh's $root and $CLOZ_DIR for the current directory; creates the inbox, as sourcing lib.sh does. */
export function stateDir(needRepo = false): { root: string; dir: string } {
	// outside a repository git says why and root stays "", as in lib.sh under `$(...)`
	const git = spawnSync("git", ["rev-parse", "--show-toplevel"], { encoding: "utf8", stdio: ["ignore", "pipe", "inherit"] });
	const root = (git.stdout ?? "").replace(/\n+$/, "");
	if (needRepo && !root) throw new Error("not in a git repository");
	const { CLOZ_HOME: home, CLOZ_ORCH_DIR: orch } = process.env;
	// an explicit CLOZ_HOME beats an orchestrator dir outside it
	const own = orch && (!home || orch.startsWith(`${home}/`)) ? orch : "";
	// a session copy (session.sh) shares the state of its main checkout
	const mark = spawnSync("git", ["rev-parse", "--git-path", "cloz-copy"], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] }).stdout?.trim();
	const key = (mark && existsSync(mark) && readFileSync(mark, "utf8").trim()) || root;
	const dir = own || `${home || `${process.env.HOME ?? homedir()}/.local/state/cloz`}/${basename(key)}-${cksum(key)}`;
	mkdirSync(join(dir, "inbox"), { recursive: true });
	return { root, dir };
}

/** names.sh agent_name. */
export function agentName(id: string, clozDir: string): string {
	const record = join(clozDir, "agents", id);
	if (clozDir && (statSync(record, { throwIfNoEntry: false })?.size ?? 0) > 0) return cat(record);
	let name = id.replace(/[A-Z]/g, (c) => c.toLowerCase()).replace(/[^a-z0-9_-]/gu, "-");
	if (!/^[a-z]/.test(name)) name = `t${name}`;
	return name.length > 32 ? `${name.slice(0, 27)}-${cksum(id).slice(-4)}` : name;
}

/** lib.sh reviewed: the ticket a review id reviews; any other id as is. */
export function reviewed(id: string, clozDir: string, root: string): string {
	if (!id.endsWith("-review")) return id;
	const ticket = cat(join(clozDir, "tickets", id));
	if (ticket.endsWith(`/issues/${id}.md`)) return id;
	const named = () => {
		try { return readdirSync(`${root}/.scratch`).some((f) => !f.startsWith(".") && existsSync(`${root}/.scratch/${f}/issues/${id}.md`)); } catch { return false; }
	};
	return ticket || isFile(join(clozDir, "briefs", `${id}.md`)) || !named() ? id.slice(0, -"-review".length) : id;
}

/** agent-state.sh worker_gone: herdr does not know the agent and the pane record is older than the start grace. */
export function workerGone(id: string, clozDir: string): boolean {
	if (spawnSync("herdr", ["agent", "get", agentName(id, clozDir)], { stdio: "ignore" }).status === 0) return false;
	const pane = statSync(join(clozDir, "panes", id), { throwIfNoEntry: false });
	const age = pane?.isFile() ? Math.floor(Date.now() / 1000) - Math.floor(pane.mtimeMs / 1000) : Infinity;
	return !(age < Number(process.env.CLOZ_DEAD_GRACE || 90));
}
