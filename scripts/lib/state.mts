// Reading cloz state files (decisions, reports). Pure file access, no decision logic: shared by cloz-decide and cloz-status.
import { spawnSync } from "node:child_process";
import { closeSync, openSync, readFileSync, readdirSync, renameSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const cache = new Map<string, string>();

/** File text, read from disk once per process; "" when the file is missing. */
export function read(path: string): string {
	let text = cache.get(path);
	if (text === undefined) {
		try { text = readFileSync(path, "utf8"); } catch { return ""; }
		cache.set(path, text);
	}
	return text;
}

let lockFd: number | undefined;

/** flock(1) on a file, waiting at most `seconds`; released by closing the returned descriptor or by the process ending.
 * Node opens files close-on-exec, so no command we start inherits it. */
export function flock(path: string, seconds?: number): number {
	const fd = openSync(path, "a");
	// flock locks the open file we share with it, so the lock outlives the flock process.
	const args = [...(seconds ? ["-w", String(seconds)] : []), "3"];
	if (spawnSync("flock", args, { stdio: ["ignore", "ignore", "inherit", fd] }).status !== 0) throw new Error(`cannot lock ${path}`);
	return fd;
}

/** Exclusive lock for changing state files, held until unlock(). */
export function lock(path: string): void {
	if (lockFd !== undefined) return;
	lockFd = flock(path, 120);
	cache.clear(); // what was read before the lock may be stale
}

export function unlock(): void {
	if (lockFd !== undefined) closeSync(lockFd);
	lockFd = undefined;
}

/** Sorted as the shell's `sort` and globs do (the user's locale), with one process. */
export function localeSort(lines: string[]): string[] {
	if (lines.length < 2) return lines;
	const r = spawnSync("sort", ["-z"], { input: lines.map((l) => `${l}\0`).join(""), encoding: "utf8", maxBuffer: Infinity });
	if (r.status !== 0) throw new Error("sort failed");
	return r.stdout.split("\0").slice(0, -1);
}

/** Write through a rename, so no reader sees half a file. */
export function write(path: string, text: string): void {
	writeFileSync(`${path}.tmp`, text);
	renameSync(`${path}.tmp`, path);
	cache.set(path, text);
}

/** A header value as stored: continuation lines are indented, so none reads as a field or as `---`. */
export const headerValue = (value: string): string => value.replaceAll("\n", "\n ");

/** Read-modify-write from the current content on disk, so a file another process moved away is never recreated. */
export function update(path: string, change: (text: string) => string): void {
	write(path, change(readFileSync(path, "utf8")));
}

export function move(from: string, to: string): void {
	renameSync(from, to);
	const text = cache.get(from);
	cache.delete(from);
	if (text !== undefined) cache.set(to, text);
}

export function markdownFiles(dir: string): string[] {
	try { return readdirSync(dir).filter((n) => n.endsWith(".md") && !n.startsWith(".")).sort().map((n) => join(dir, n)); }
	catch { return []; }
}

/** Lines before the first `---`: the header. Body lines are just text. */
export function header(text: string): string[] {
	const lines = text.split("\n");
	const end = lines.indexOf("---");
	return end < 0 ? lines : lines.slice(0, end);
}

export function field(text: string, key: string): string {
	return header(text).find((l) => l.startsWith(`${key}: `))?.slice(key.length + 2) ?? "";
}

const KEY = /^(id|from|worker|type|project|urgency|status|created|expires_at|preview|why|example|title|stale|stale_reason|escalation): /;

/** A header value with its continuation lines (a value written with newlines). */
export function fullField(text: string, key: string): string {
	const lines = header(text);
	const at = lines.findIndex((l) => l.startsWith(`${key}: `));
	if (at < 0) return "";
	let end = at + 1;
	while (end < lines.length && !KEY.test(lines[end])) end++;
	return [lines[at].slice(key.length + 2), ...lines.slice(at + 1, end).map((l) => l.replace(/^ /, ""))].join("\n").replace(/\n+$/, "");
}

/** Last `key: value` anywhere: the footer lines follow the body. */
export function footer(text: string, key: string): string {
	return text.split("\n").findLast((l) => l.startsWith(`${key}: `))?.slice(key.length + 2) ?? "";
}

/** The word after `STATUS:` in a worker report; "" when there is none. */
export function reportStatus(text: string): string {
	return /^STATUS: *([A-Z]*)/m.exec(text)?.[1] ?? "";
}
