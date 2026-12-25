import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { recognizeDestructiveCommands } from "../lib/vendor/gentle-pi/destructive-command-guard.ts";
import { confirmDialog, describeDeletion, explain } from "../lib/confirm-delete.ts";
import { sameFile } from "../lib/corte.ts";
import { isSafeRemoval } from "../lib/safe-rm.ts";
import { isSensitiveRepositoryPath } from "../lib/vendor/gentle-pi/sensitive-paths.ts";
import { type FormDetails, readForm } from "../lib/typed-question.ts";
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, isAbsolute, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

// Workers are only launched by `cloz-spawn <profile> ...` (profile + deterministic placement): raw herdr launch verbs are refused.
export const HERDR_LAUNCH = /\bherdr\s+(agent\s+start|pane\s+(split|run)|tab\s+create|workspace\s+create)\b/;

// Profile `DENY=` actions. shortcut: pattern match is not a sandbox (`sh -c`, aliases or scripts get past it).
export const DENY_PATTERNS: Record<string, RegExp> = {
	push: /\bgit\s+push\b/,
	merge: /\bgh\s+pr\s+merge\b/,
	send: /\bcloz-send\b/,
};

/** `git stash` in any form but list/show: the stash is shared by every worktree. */
export function stashes(command: string): boolean {
	let found = false;
	recognizeDestructiveCommands(command, 0, (action, args) => { if (action === "stash" && args[0] !== "list" && args[0] !== "show" && args[0] !== "--help") found = true; });
	return found;
}

// Workers only: the ticket-gate escape is the human's, and flow state (inbox, decisions...) belongs in the state dir.
export const TICKET_ESCAPE = /\bCLOZ_ANY_TICKET=1\b[^;&|\n]*\bcloz-spawn\b|\bexport\s+CLOZ_ANY_TICKET=1\b/;
export const flowStateInRepo = (path: string, cwd: string): boolean => /^(inbox|decisions|done|\.cloz|\.local\/state\/cloz)\//.test(relative(cwd, resolve(cwd, path)));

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

// Small path (scripts/small.sh): while open, the script decides each orchestrator code write. undefined = none open
// (ask as usual), "" = allowed, else why not.
const SMALL = fileURLToPath(new URL("../../scripts/small.sh", import.meta.url));
export function smallPath(path: string, cwd: string, content: string): string | undefined {
	const r = spawnSync(SMALL, ["check", resolve(cwd, path)], { cwd, input: content, encoding: "utf8" });
	return r.status === 0 ? "" : r.status === 1 ? r.stdout.trim() || `Small path: the check failed, so the write is refused. ${r.stderr.trim()}` : undefined;
}

/** The file pi's write/edit will really touch (its expandPath): odd spaces, a leading "@", "~" and file:// URLs. */
export function toolPath(path: string): string {
	const p = path.replace(/[\u00A0\u2000-\u200A\u202F\u205F\u3000]/g, " ").replace(/^@/, "");
	if (p === "~" || p.startsWith("~/")) return join(homedir(), p.slice(2));
	return p.startsWith("file://") ? fileURLToPath(p) : p;
}

type Edit = { oldText?: string; newText?: string };
/** The file as this write or edit would leave it. */
function after(path: string, cwd: string, input: { content?: unknown; edits?: Edit[] } & Edit): string {
	if (typeof input.content === "string") return input.content;
	let text = "";
	try { text = readFileSync(resolve(cwd, path), "utf8"); } catch { /* new file */ }
	for (const { oldText, newText = "" } of input.edits ?? [input]) {
		// not found as written (the tool matches loosely): count the new text on top
		text = oldText && text.includes(oldText) ? text.replace(oldText, () => newText) : `${text}\n${newText}`;
	}
	return text;
}

// Planning gates (cloz-phase): `cloz-phase approve` only after the human answered an ask_user_question form, and tickets
// (.scratch/<f>/issues/NN-*.md) are written only once .scratch/<f>/.approved has "tickets". Escape: CLOZ_ANY_TICKET=1.
// The one ticket of .scratch/small-<slug>/ needs none (ticket-check.sh checks the same); fix tickets beside it do not count.
export const PHASE_APPROVE = /(^|[;&|(]\s*|\s)cloz-phase\s+approve\b/;
const TICKET_CHECK = fileURLToPath(new URL("../../scripts/ticket-check.sh", import.meta.url));
export function ticketsApproved(path: string, cwd: string): boolean {
	const m = resolve(cwd, path).match(/^(.*\/\.scratch\/[^/]+)\/issues\/[^/]+\.md$/);
	if (!m) return true;
	// the rule for a small-<slug> feature (which tickets are filed fixes) lives in ticket-check.sh only
	if (spawnSync(TICKET_CHECK, ["--first", `${m[1]}/issues`, basename(path)]).status === 0) return true;
	try { return readFileSync(`${m[1]}/.approved`, "utf8").split("\n").includes("tickets"); } catch { return false; }
}

// Free by default; asks only for recognized destructive shell commands and for writes to sensitive
// paths (.ssh, .env, keys, auth.json). Never asks about reading or about directories.
// shortcut: pattern matching is not a sandbox (obfuscated commands pass), upgrade only if that bites.
export default function guard(pi: ExtensionAPI): void {
	let orchestrator = false;
	let answered = false; // a human answered an ask_user_question form since the last `cloz-phase approve`
	const worker = process.env.CLOZ_WORKER === "1";
	const denied = worker ? (process.env.CLOZ_DENY ?? "").split(",").filter((a) => DENY_PATTERNS[a]) : [];
	const readonly = worker && process.env.CLOZ_READONLY === "1"; // set by cloz-spawn when the profile has no `edit` tool
	pi.on("input", (event) => {
		if (ORCH_MARK.test(event.text)) orchestrator = true;
		return { action: "continue" as const };
	});
	pi.on("session_start", (_e, ctx) => { // resumed orchestrator sessions keep the rule
		if (!worker && ORCH_MARK.test(JSON.stringify(ctx.sessionManager.getEntries()))) orchestrator = true;
	});
	pi.on("tool_result", (event) => {
		if (event.toolName !== "ask_user_question" || event.isError) return undefined;
		const form = readForm(event.details as FormDetails | undefined);
		answered = form.answered; // the latest form decides: a typed question also withdraws an unused answer
		return form.reminder ? { content: [...event.content, { type: "text" as const, text: form.reminder }] } : undefined;
	});
	pi.on("tool_call", async (event, ctx) => {
		const input = event.input as { command?: unknown; path?: unknown; file_path?: unknown };
		let what: string | undefined;
		if (!worker && event.toolName === "read" && typeof input.path === "string" && ORCH_MARK.test(input.path)) orchestrator = true;
		const previous = !worker && event.toolName === "read" && typeof input.path === "string" ? ctx.sessionManager?.getHeader()?.parentSession : undefined;
		if (previous && sameFile(input.path as string, ctx.cwd, previous)) return { block: true, reason: `That is the previous session's transcript: never read it whole. Search it for the missing fact: \`rg -m5 -o '.{0,200}<term>.{0,200}' ${previous}\`.` };
		if (event.toolName === "bash" && typeof input.command === "string") {
			if (HERDR_LAUNCH.test(input.command)) return { block: true, reason: "Do not launch workers with herdr directly: use `cloz-spawn <profile> <skill> <task-id> <ticket>` (profiles: `cloz-profiles list`)." };
			const hit = denied.find((a) => DENY_PATTERNS[a].test(input.command as string));
			if (hit) return { block: true, reason: `Your role may not ${hit} (denied by profile). Report the ${hit} you want in your inbox report instead.` };
			if (worker && stashes(input.command)) return { block: true, reason: "No `git stash` in workers: the stash is shared by all worktrees. Commit on your own branch instead (`list` and `show` are fine)." };
			if (worker && TICKET_ESCAPE.test(input.command)) return { block: true, reason: "`CLOZ_ANY_TICKET=1` skips the spec and ticket gate, which is the human's call. Write the ticket, or ask in your inbox report." };
			if (!worker && PHASE_APPROVE.test(input.command)) {
				if (!answered) return { block: true, reason: "Approvals are the human's: end your turn with the spec/breakdown as the final message, after the reply ask with ask_user_question (approve / change), and run `cloz-phase approve` only after they approve." };
				answered = false;
			}
			if (LONG_SLEEP.test(input.command)) return { block: true, reason: "Long foreground `sleep` blocks the whole turn. Use `bg_run` if you have it (it notifies on completion). If not, run the command you are waiting for directly, or check in steps of `sleep 20`." };
			if (!worker && ORCH_MARK.test(input.command)) orchestrator = true;
			const found = recognizeDestructiveCommands(input.command);
			if (found.length > 0 && !isSafeRemoval(input.command, ctx.cwd)) what = `Destructive command (${[...new Set(found.map((m) => m.kind))].join(", ")}):\n${input.command}`;
		} else if (event.toolName === "write" || event.toolName === "edit") {
			const path = toolPath(typeof input.path === "string" ? input.path : typeof input.file_path === "string" ? input.file_path : "");
			if (readonly && path && !orchestratorMayWrite(path, ctx.cwd)) return { block: true, reason: "Read-only role: you may only write reports/notes (.scratch/, *.md) or files outside the repo. Report the change you want in your inbox file instead." };
			if (!worker && orchestrator && process.env.CLOZ_ANY_TICKET !== "1" && path && !ticketsApproved(path, ctx.cwd)) return { block: true, reason: "Tickets are written only after the human approves the breakdown: end your turn with it as the final message, after the reply ask (ask_user_question), then `cloz-phase approve tickets` (spec first: `cloz-phase approve spec`)." };
			if (worker && path && flowStateInRepo(path, ctx.cwd)) return { block: true, reason: "Flow state (inbox, decisions, done) belongs in the state dir, never in the repo: use the path in your prompt." };
			if (path && isSensitiveRepositoryPath(path)) what = `${event.toolName} to a sensitive path:\n${path}`;
			// shortcut: bash writes (sed -i, >) are not caught; upgrade if an orchestrator routes around this.
			else if (path && orchestrator && !worker && !orchestratorMayWrite(path, ctx.cwd)) {
				const small = smallPath(path, ctx.cwd, after(path, ctx.cwd, event.input as Parameters<typeof after>[2]));
				if (small !== undefined) return small ? { block: true, reason: small } : undefined;
				const reason = "You are the orchestrator: you never implement. Write a ticket (/skill:cloz-plan) and `cloz-spawn` a worker; \"edit this branch directly\" means a worker on this branch.";
				if (!ctx.hasUI) return { block: true, reason };
				return (await ctx.ui.confirm("Orchestrator wants to edit code itself", `${path}\n\nAllow? (No = spawn a worker instead)`)) ? undefined : { block: true, reason };
			}
		}
		if (!what) return undefined;
		// Workers have a TUI but nobody watching it: a dialog would hang them.
		if (worker || !ctx.hasUI) return { block: true, reason: `Blocked without a human to confirm. ${what}${worker ? "\nDo not retry: if the ticket needs it, ask for it in your inbox report." : ""}` };
		pi.events.emit("cloz:confirm:blocked", { active: true, label: "Confirm destructive action" }); // herdr sidebar icon
		try {
			let ok: boolean | undefined;
			if (event.toolName === "bash" && ctx.mode === "tui") { // a destructive command: the explained dialog
				const command = String(input.command);
				const dialog = confirmDialog(command, describeDeletion(command, ctx.cwd), (signal) => explain(ctx, command, signal));
				ok = await ctx.ui.custom<boolean>(dialog, { overlay: true, overlayOptions: { anchor: "center", width: 72, margin: 1 }, blocked: { kind: "permission", message: "Confirmar borrado" } });
			} else ok = await ctx.ui.confirm("Confirm", what);
			return ok === true ? undefined : { block: true, reason: "Blocked by the user." };
		} finally {
			pi.events.emit("cloz:confirm:blocked", { active: false });
		}
	});
}
