import { execFileSync } from "node:child_process";
import { existsSync, readFileSync, statSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import type { ExtensionAPI, ExtensionCommandContext } from "@earendil-works/pi-coding-agent";
import { decide, kickoffPrompt, relevoPrompt, type RotateState } from "../lib/rotate.ts";

// Orchestrator context rotation. Threshold (tokens) = env CLOZ_ROTATE_AT, else ROTATE_AT in ~/.config/cloz/budget.conf; 0 or unset = off.
// Never in cloz-spawn workers (they get CLOZ_WORKER=1), only in the session you talk to.
// Flow: agent_settled over threshold -> ask the agent for a handoff file -> next agent_settled -> /rotate opens a new session
// whose first message points at that file. newSession only exists in commands (deadlock risk in events), hence the /rotate command.
function configured(): number {
	if (process.env.CLOZ_WORKER === "1") return 0;
	if (process.env.CLOZ_ROTATE_AT !== undefined) return Number(process.env.CLOZ_ROTATE_AT) || 0;
	try {
		const m = /^ROTATE_AT=(\d+)/m.exec(readFileSync(join(homedir(), ".config", "cloz", "budget.conf"), "utf8"));
		return m ? Number(m[1]) : 0;
	} catch {
		return 0;
	}
}
const threshold = configured();
const scripts = join(dirname(fileURLToPath(import.meta.url)), "..", "..", "scripts");

/** The state dir of the project at cwd, via the same lib.sh every cloz script uses. */
function relevoPath(cwd: string): string | undefined {
	try {
		const dir = execFileSync("bash", ["-c", `. "${join(scripts, "lib.sh")}"; printf %s "$CLOZ_DIR"`], { cwd, encoding: "utf8" }).trim();
		return dir ? join(dir, "relevo.md") : undefined;
	} catch {
		return undefined; // not in a git repo: rotation stays off
	}
}

export default function rotate(pi: ExtensionAPI): void {
	let state: RotateState = "idle";
	let askedAt = 0;
	let path: string | undefined;

	const fresh = (p: string): boolean => existsSync(p) && statSync(p).mtimeMs >= askedAt && statSync(p).size > 0;

	pi.on("agent_settled", async (_e, ctx) => {
		if (threshold <= 0) return;
		path ??= relevoPath(ctx.cwd);
		if (!path) return;
		const { action, next } = decide({ state, tokens: ctx.getContextUsage()?.tokens, threshold, relevoFresh: fresh(path) });
		state = next;
		if (action === "ask-relevo") {
			askedAt = Date.now();
			pi.sendUserMessage(relevoPrompt(path));
		} else if (action === "rotate") {
			pi.sendUserMessage("/rotate", { expandPromptTemplates: true });
		} else if (action === "give-up") {
			ctx.ui.notify(`Rotation skipped: ${path} was not written. Fix it by hand or run /rotate.`, "error");
		}
	});

	const rotateNow = async (_args: string, ctx: ExtensionCommandContext): Promise<void> => {
		const p = path ?? relevoPath(ctx.cwd);
		if (!p || !existsSync(p)) return ctx.ui.notify("No handoff file; nothing to rotate with.", "error");
		await ctx.waitForIdle();
		const kickoff = kickoffPrompt(p);
		const parentSession = ctx.sessionManager.getSessionFile();
		state = "idle";
		await ctx.newSession({ parentSession, withSession: async (next) => { await next.sendUserMessage(kickoff); } });
	};
	pi.registerCommand("rotate", { description: "Replace this session with a fresh one that reads the handoff file", handler: rotateNow });
}
