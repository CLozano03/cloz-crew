import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { recognizeDestructiveCommands } from "../lib/vendor/gentle-pi/destructive-command-guard.ts";
import { isSafeRemoval } from "../lib/safe-rm.ts";
import { isSensitiveRepositoryPath } from "../lib/vendor/gentle-pi/sensitive-paths.ts";

// Workers are only launched by `cloz-spawn <profile> ...` (profile + deterministic placement): raw herdr launch verbs are refused.
export const HERDR_LAUNCH = /\bherdr\s+(agent\s+start|pane\s+(split|run)|tab\s+create|workspace\s+create)\b/;

// A foreground `sleep` of 30s or more freezes the turn (steering only lands after the tool ends): use bg_run.
export const LONG_SLEEP = /(^|[;&|(]\s*|\s)sleep\s+(\d{3,}|[3-9]\d)(\.\d+)?\s*[smhd]?\b/;

// Free by default; asks only for recognized destructive shell commands and for writes to sensitive
// paths (.ssh, .env, keys, auth.json). Never asks about reading or about directories.
// shortcut: pattern matching is not a sandbox (obfuscated commands pass), upgrade only if that bites.
export default function guard(pi: ExtensionAPI): void {
	pi.on("tool_call", async (event, ctx) => {
		const input = event.input as { command?: unknown; path?: unknown; file_path?: unknown };
		let what: string | undefined;
		if (event.toolName === "bash" && typeof input.command === "string") {
			if (HERDR_LAUNCH.test(input.command)) return { block: true, reason: "Do not launch workers with herdr directly: use `cloz-spawn <profile> <skill> <task-id> <ticket>` (profiles: `cloz-profiles list`)." };
			if (LONG_SLEEP.test(input.command)) return { block: true, reason: "Long foreground `sleep` blocks the whole turn. Use `bg_run` (it notifies on completion) instead of sleeping/polling." };
			const found = recognizeDestructiveCommands(input.command);
			if (found.length > 0 && !isSafeRemoval(input.command, ctx.cwd)) what = `Destructive command (${[...new Set(found.map((m) => m.kind))].join(", ")}):\n${input.command}`;
		} else if (event.toolName === "write" || event.toolName === "edit") {
			const path = typeof input.path === "string" ? input.path : typeof input.file_path === "string" ? input.file_path : "";
			if (path && isSensitiveRepositoryPath(path)) what = `${event.toolName} to a sensitive path:\n${path}`;
		}
		if (!what) return undefined;
		if (!ctx.hasUI) return { block: true, reason: `Blocked without a human to confirm. ${what}` };
		pi.events.emit("cloz:confirm:blocked", { active: true, label: "Confirm destructive action" }); // herdr sidebar icon
		try {
			return (await ctx.ui.confirm("Confirm", what)) ? undefined : { block: true, reason: "Blocked by the user." };
		} finally {
			pi.events.emit("cloz:confirm:blocked", { active: false });
		}
	});
}
