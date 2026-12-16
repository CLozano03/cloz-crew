import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { recognizeDestructiveCommands } from "../lib/vendor/gentle-pi/destructive-command-guard.ts";
import { isSafeRemoval } from "../lib/safe-rm.ts";
import { isSensitiveRepositoryPath } from "../lib/vendor/gentle-pi/sensitive-paths.ts";
import { isAbsolute, relative, resolve } from "node:path";

// Workers are only launched by `cloz-spawn <profile> ...` (profile + deterministic placement): raw herdr launch verbs are refused.
export const HERDR_LAUNCH = /\bherdr\s+(agent\s+start|pane\s+(split|run)|tab\s+create|workspace\s+create)\b/;

// A foreground `sleep` of 30s or more freezes the turn (steering only lands after the tool ends): use bg_run.
export const LONG_SLEEP = /(^|[;&|(]\s*|\s)sleep\s+(\d{3,}|[3-9]\d)(\.\d+)?\s*[smhd]?\b/;

// A session becomes an orchestrator once it loads cloz-orchestrate or runs cloz-spawn. From then on it may only write
// tickets/specs/notes (.scratch/, *.md) or files outside the repo; code edits need an explicit human confirm.
// ("edit this branch directly" means a worker on this branch, not the orchestrator.)
export const ORCH_MARK = /\/skill:cloz-orchestrate\b|<skill name="cloz-orchestrate"|cloz-orchestrate\/SKILL\.md|(^|[;&|(]\s*|\s)cloz-spawn\s/;
export function orchestratorMayWrite(path: string, cwd: string): boolean {
	const rel = relative(cwd, resolve(cwd, path));
	if (rel.startsWith("..") || isAbsolute(rel)) return true; // outside the repo (state dir, inbox)
	return rel.split("/")[0] === ".scratch" || rel.endsWith(".md");
}

// Free by default; asks only for recognized destructive shell commands and for writes to sensitive
// paths (.ssh, .env, keys, auth.json). Never asks about reading or about directories.
// shortcut: pattern matching is not a sandbox (obfuscated commands pass), upgrade only if that bites.
export default function guard(pi: ExtensionAPI): void {
	let orchestrator = false;
	const worker = process.env.CLOZ_WORKER === "1";
	pi.on("input", (event) => {
		if (ORCH_MARK.test(event.text)) orchestrator = true;
		return { action: "continue" as const };
	});
	pi.on("session_start", (_e, ctx) => { // resumed orchestrator sessions keep the rule
		if (!worker && ORCH_MARK.test(JSON.stringify(ctx.sessionManager.getEntries()))) orchestrator = true;
	});
	pi.on("tool_call", async (event, ctx) => {
		const input = event.input as { command?: unknown; path?: unknown; file_path?: unknown };
		let what: string | undefined;
		if (!worker && event.toolName === "read" && typeof input.path === "string" && ORCH_MARK.test(input.path)) orchestrator = true;
		if (event.toolName === "bash" && typeof input.command === "string") {
			if (HERDR_LAUNCH.test(input.command)) return { block: true, reason: "Do not launch workers with herdr directly: use `cloz-spawn <profile> <skill> <task-id> <ticket>` (profiles: `cloz-profiles list`)." };
			if (LONG_SLEEP.test(input.command)) return { block: true, reason: "Long foreground `sleep` blocks the whole turn. Use `bg_run` (it notifies on completion) instead of sleeping/polling." };
			if (!worker && ORCH_MARK.test(input.command)) orchestrator = true;
			const found = recognizeDestructiveCommands(input.command);
			if (found.length > 0 && !isSafeRemoval(input.command, ctx.cwd)) what = `Destructive command (${[...new Set(found.map((m) => m.kind))].join(", ")}):\n${input.command}`;
		} else if (event.toolName === "write" || event.toolName === "edit") {
			const path = typeof input.path === "string" ? input.path : typeof input.file_path === "string" ? input.file_path : "";
			if (path && isSensitiveRepositoryPath(path)) what = `${event.toolName} to a sensitive path:\n${path}`;
			// shortcut: bash writes (sed -i, >) are not caught; upgrade if an orchestrator routes around this.
			else if (path && orchestrator && !worker && !orchestratorMayWrite(path, ctx.cwd)) {
				const reason = "You are the orchestrator: you never implement. Write a ticket (/cloz-plan) and `cloz-spawn` a worker; \"edit this branch directly\" means a worker on this branch.";
				if (!ctx.hasUI) return { block: true, reason };
				return (await ctx.ui.confirm("Orchestrator wants to edit code itself", `${path}\n\nAllow? (No = spawn a worker instead)`)) ? undefined : { block: true, reason };
			}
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
