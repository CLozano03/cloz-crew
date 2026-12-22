// Reading cloz state files (decisions, reports). Pure file access, no decision logic: shared by cloz-decide and cloz-status.
import { readFileSync, readdirSync, renameSync, writeFileSync } from "node:fs";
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

/** Read-modify-write from the current content on disk, so a file another process moved away is never recreated. */
export function update(path: string, change: (text: string) => string): void {
	const text = change(readFileSync(path, "utf8"));
	writeFileSync(`${path}.tmp`, text);
	renameSync(`${path}.tmp`, path);
	cache.set(path, text);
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
	return [lines[at].slice(key.length + 2), ...lines.slice(at + 1, end)].join("\n").replace(/\n+$/, "");
}

/** Last `key: value` anywhere: the footer lines follow the body. */
export function footer(text: string, key: string): string {
	return text.split("\n").findLast((l) => l.startsWith(`${key}: `))?.slice(key.length + 2) ?? "";
}

/** The word after `STATUS:` in a worker report; "" when there is none. */
export function reportStatus(text: string): string {
	return /^STATUS: *([A-Z]*)/m.exec(text)?.[1] ?? "";
}
