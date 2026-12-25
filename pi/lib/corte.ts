import { realpathSync } from "node:fs";
import { homedir } from "node:os";
import { resolve } from "node:path";

export const MAX_LINES = 40;

export const relayPrompt = (path: string, skill: string): string =>
	`This session is about to be replaced (/corte). Read ${skill} and follow it, with these changes: overwrite ${path} (not the temp dir), ` +
	`max ${MAX_LINES} lines, and write only the exact next step and context stored in no file (arguments, reasoning). ` +
	`Then stop; do not do anything else.`;

/** Why the summary cannot start a new session; undefined = it can. */
export function summaryError(file: { mtimeMs: number; text: string } | undefined, askedAt: number): string | undefined {
	if (!file) return "it was not written";
	if (!file.text.trim()) return "it is empty";
	if (file.mtimeMs < askedAt) return "it is older than the request";
	const lines = file.text.trimEnd().split("\n").length;
	return lines > MAX_LINES ? `it has ${lines} lines (max ${MAX_LINES})` : undefined;
}

export const kickoffPrompt = (summary: string, prefs: string, transcript?: string): string =>
	`You are the continuation of a previous session that was cut to free context. Read ${summary}, run \`cloz-status\` and ` +
	`\`cloz-decide list\`, and read ${prefs} (standing rules; may not exist). ` +
	(transcript ? `The old transcript is ${transcript}: search it (bounded, e.g. \`rg -m5\`) only for a specific missing fact, never read it whole. ` : "") +
	`Then continue with the next step without waiting, unless it needs a human decision.`;

/** True when a tool's `path` argument names `file` (relative, ~, @ and symlinks included). */
export function sameFile(path: string, cwd: string, file: string): boolean {
	const real = (p: string): string => {
		const abs = resolve(cwd, p.replace(/^@/, "").replace(/^~(?=\/)/, homedir()));
		try { return realpathSync(abs); } catch { return abs; }
	};
	return real(path) === real(file);
}
