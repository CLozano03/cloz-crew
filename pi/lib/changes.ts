// Git model of the changes viewer (Alt+G): every worktree of a repo against its base, read-only.
// Idea and status model from gentle-shell's lib/shell-changes.ts (MIT, see ../LICENSE-gentle-pi).
import { execFile } from "node:child_process";
import { existsSync, realpathSync } from "node:fs";
import { lstat, readFile, readlink } from "node:fs/promises";
import { join } from "node:path";

export type Status = "M" | "A" | "D" | "R" | "U";
export interface FileChange { status: Status; path: string; from?: string }
export interface Worktree { root: string; branch: string; base: string; files: FileChange[]; note?: string }
/** A patch, or a note saying why there is none. */
export interface Diff { text?: string; note?: string }

export const DIFF_MAX_BYTES = 1024 * 1024;
const DIFF_MAX_LINES = 20_000;
const TIMEOUT_MS = 10_000;
const EMPTY_TREE = "4b825dc642cb6eb9a060e54bf8d69288fbee4904";
const TOO_LARGE = "Diff too large: press o to open the file.";
const BINARY = "Binary file: no diff.";

// Never writes: no optional index refresh (status and diff), no fsmonitor program; callers add --no-ext-diff/--no-textconv.
// shortcut: clean filters from the repo config (git-lfs) still run, as in `git status`; disabling them shows false changes.
function git(cwd: string, args: string[], maxBuffer = 16 * DIFF_MAX_BYTES): Promise<string> {
	const env: NodeJS.ProcessEnv = { ...process.env, GIT_OPTIONAL_LOCKS: "0" };
	delete env.GIT_DIR; delete env.GIT_WORK_TREE; delete env.GIT_INDEX_FILE;
	const fixed = ["--no-optional-locks", "--literal-pathspecs", "-c", "core.fsmonitor=false", "-c", "diff.autoRefreshIndex=false"];
	return new Promise((resolve, reject) => {
		execFile("git", [...fixed, ...args], { cwd, env, maxBuffer, timeout: TIMEOUT_MS, killSignal: "SIGKILL" }, (err, out) => err ? reject(err) : resolve(out));
	});
}
const line = (cwd: string, ...args: string[]) => git(cwd, args).then((s) => s.trim(), () => "");

/** The base `cloz-wt` recorded next to the worktree, else the merge-base with the default branch, else HEAD. */
async function baseOf(root: string): Promise<string> {
	if (!await line(root, "rev-parse", "--verify", "-q", "HEAD")) return EMPTY_TREE;
	const recorded = /^base=([0-9a-f]{40,64})$/m.exec(await readFile(`${root}.env`, "utf8").catch(() => ""))?.[1];
	if (recorded && await git(root, ["merge-base", "--is-ancestor", recorded, "HEAD"]).then(() => true, () => false)) return recorded;
	const origin = (await line(root, "symbolic-ref", "-q", "--short", "refs/remotes/origin/HEAD")).replace(/^origin\//, "");
	for (const branch of [process.env.CLOZ_BASE_BRANCH, "develop", origin, "main", "master"]) {
		const base = branch && await line(root, "merge-base", "HEAD", `refs/heads/${branch}`);
		if (base) return base;
	}
	return "HEAD";
}

/** Commits over the base, then the uncommitted state on top: one net entry per current path. */
function merge(committed: string, porcelain: string): FileChange[] {
	const files = new Map<string, FileChange>();
	const c = committed.split("\0");
	for (let i = 0; i + 1 < c.length;) {
		const code = c[i++]![0]!;
		if (code === "R") { const from = c[i++]!, path = c[i++]!; files.set(path, { status: "R", path, from }); }
		else { const path = c[i++]!; files.set(path, { status: code === "A" || code === "D" ? code : "M", path }); }
	}
	const s = porcelain.split("\0");
	for (let i = 0; i < s.length; i++) {
		const xy = s[i]!.slice(0, 2), path = s[i]!.slice(3);
		if (!path) continue;
		const from = /[RC]/.test(xy) ? s[++i] : undefined;
		if (path.endsWith("/")) continue; // a nested repository, not a file
		const old = files.get(from ?? path);
		if (xy === "??") files.set(path, { status: "U", path });
		else if (xy.includes("D")) {
			if (old?.status === "A" || xy === "AD") files.delete(path);
			else files.set(path, { status: "D", path, from: old?.from });
		} else if (from && xy.includes("R")) {
			files.delete(from);
			files.set(path, old?.status === "A" ? { status: "A", path } : { status: "R", path, from: old?.from ?? from });
		} else files.set(path, old ?? { status: /[AC]/.test(xy) ? "A" : "M", path });
	}
	return [...files.values()].sort((a, b) => a.path.localeCompare(b.path));
}

async function loadWorktree(root: string, branch: string): Promise<Worktree> {
	const tree: Worktree = { root, branch, base: "HEAD", files: [] };
	if (!existsSync(root)) return { ...tree, note: "folder is missing" };
	try {
		// A broken .git would make git answer for an enclosing repository.
		if (realpathSync((await git(root, ["rev-parse", "--show-toplevel"])).replace(/\n$/, "")) !== realpathSync(root)) throw new Error();
		tree.base = await baseOf(root);
		const [committed, porcelain] = await Promise.all([
			tree.base === EMPTY_TREE ? "" : git(root, ["diff", "--no-ext-diff", "--no-textconv", "--ignore-submodules=dirty", "--name-status", "-M", "-z", tree.base, "HEAD", "--"]),
			git(root, ["status", "--porcelain=v1", "-z", "--untracked-files=all", "--renames", "--ignore-submodules=dirty"]),
		]);
		tree.files = merge(committed, porcelain);
	} catch (error) {
		tree.note = (error as { killed?: boolean }).killed ? "git timed out" : "git failed (broken worktree?)";
	}
	return tree;
}

/** Worktrees with changes or a problem; undefined when `cwd` is not in a git repository. */
export async function loadChanges(cwd: string): Promise<Worktree[] | undefined> {
	let list: string;
	try { list = await git(cwd, ["worktree", "list", "--porcelain", "-z"]); } catch { return undefined; }
	const all = list.split("\0\0").flatMap((record) => {
		const fields = record.split("\0");
		const root = fields.find((f) => f.startsWith("worktree "))?.slice(9);
		if (!root || fields.includes("bare")) return [];
		return [loadWorktree(root, fields.find((f) => f.startsWith("branch "))?.slice("branch refs/heads/".length) ?? "detached")];
	});
	return (await Promise.all(all)).filter((t) => t.files.length || t.note);
}

async function untracked(path: string): Promise<Diff> {
	const stat = await lstat(path);
	if (stat.isSymbolicLink()) return { text: `@@ symlink @@\n+${await readlink(path)}` };
	if (!stat.isFile()) return { note: "Not a regular file: no diff." };
	if (stat.size > DIFF_MAX_BYTES) return { note: TOO_LARGE };
	const body = await readFile(path);
	if (body.includes(0)) return { note: BINARY };
	if (!body.length) return { note: "Empty file." };
	return { text: `@@ new file @@\n${body.toString().replace(/\n$/, "").replace(/^/gm, "+")}` };
}

export async function loadDiff(tree: Worktree, file: FileChange): Promise<Diff> {
	try {
		let diff: Diff;
		if (file.status === "U") diff = await untracked(join(tree.root, file.path));
		else {
			const out = await git(tree.root, ["diff", "--no-ext-diff", "--no-textconv", "--no-color", "--ignore-submodules=dirty", "-M", tree.base, "--", ...(file.from ? [file.from] : []), file.path], DIFF_MAX_BYTES);
			const hunk = out.search(/^@@/m);
			diff = hunk >= 0 ? { text: out.slice(hunk).replace(/\n$/, "") } : { note: /^Binary files /m.test(out) ? BINARY : "No content changes (rename, mode or empty file)." };
		}
		return diff.text && diff.text.split("\n").length > DIFF_MAX_LINES ? { note: TOO_LARGE } : diff;
	} catch (error) {
		const e = error as { code?: string; killed?: boolean };
		return { note: e.code === "ERR_CHILD_PROCESS_STDIO_MAXBUFFER" ? TOO_LARGE : e.killed ? "git timed out." : "Could not read the diff." };
	}
}
