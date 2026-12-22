// `/corte`: the human replaces the orchestrator session with a fresh one that starts from a short summary. Never automatic, never in workers.
import { execFileSync } from "node:child_process";
import { readFileSync, statSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { kickoffPrompt, relayPrompt, summaryError } from "../lib/corte.ts";
import { ORCH_MARK } from "./guard.ts";

const repo = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

/** The state dir of the project at cwd, via the same lib.sh every cloz script uses. Throws outside a git repo. */
const stateDir = (cwd: string): string =>
	execFileSync("bash", ["-c", `. "${join(repo, "scripts", "lib.sh")}"; printf %s "$CLOZ_DIR"`], { cwd, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] }).trim();

/** Commands of the running pi-background-tasks tasks (its EventBus API). No answer = not installed = none. */
function runningTasks(pi: ExtensionAPI): Promise<string[]> {
	const id = `corte-${Date.now()}`;
	return new Promise((done, fail) => {
		const timer = setTimeout(() => (off(), done([])), 2000);
		const off = pi.events.on("pi-background-tasks:response:v1", (data) => {
			const r = data as { request_id: string; ok: boolean; error?: string; result?: { tasks: { status: string; command: string }[] } };
			if (r.request_id !== id) return;
			clearTimeout(timer);
			off();
			if (r.ok) done(r.result!.tasks.filter((t) => t.status === "running").map((t) => t.command));
			else fail(new Error(`cannot list background tasks: ${r.error}`));
		});
		pi.events.emit("pi-background-tasks:request:v1", { schema_version: "pi-background-tasks.extension-request.v1", request_id: id, operation: "status", payload: {} });
	});
}

const summary = (path: string) => {
	try {
		return { mtimeMs: statSync(path).mtimeMs, text: readFileSync(path, "utf8") };
	} catch {
		return undefined;
	}
};

export default function corte(pi: ExtensionAPI): void {
	if (process.env.CLOZ_WORKER === "1") return;
	let settled: ((aborted: boolean) => void) | undefined;
	let cutting = false;
	pi.on("agent_settled", (event) => settled?.(event.aborted));

	pi.registerCommand("corte", {
		description: "Summarize, open a new session and continue from the summary",
		handler: async (_args, ctx) => {
			if (cutting) return;
			cutting = true;
			const fail = (reason: string) => ctx.ui.notify(`/corte: session unchanged, ${reason}`, "error");
			// crew-inbox stops taking new reports and hands back the one in hand; absent = no promise.
			const reports: { paused: boolean; idle?: Promise<void> } = { paused: true };
			try {
				pi.events.emit("cloz:reports", reports);
				await reports.idle;
				const dir = stateDir(ctx.cwd);
				const tasks = await runningTasks(pi);
				if (tasks.length && !(await ctx.ui.confirm("The cut kills these background tasks. Continue?", tasks.join("\n")))) return;
				await ctx.waitForIdle();
				const path = join(dir, "relevo.md");
				const askedAt = Date.now() - 50; // file mtimes use a coarser clock and can trail Date.now()
				// Not waitForIdle: it can resolve before the run that sendUserMessage starts has begun.
				const aborted = new Promise<boolean>((done) => (settled = done));
				pi.sendUserMessage(relayPrompt(path, join(repo, "skills", "cloz-handoff", "SKILL.md")));
				if (await aborted) return fail("the summary turn was aborted");
				await ctx.waitForIdle();
				const error = summaryError(summary(path), askedAt);
				if (error) return fail(`bad summary ${path}: ${error}`);
				const parentSession = ctx.sessionManager.getSessionFile();
				let kickoff = kickoffPrompt(path, join(dir, "prefs.md"), parentSession);
				// Keeps the guard's orchestrator write rule on in the new session.
				if (ORCH_MARK.test(JSON.stringify(ctx.sessionManager.getEntries()))) kickoff += ` You are the orchestrator: follow ${join(repo, "skills", "cloz-orchestrate", "SKILL.md")}.`;
				// Only `next` from here on: pi, ctx and this instance are stale after the switch.
				const { cancelled } = await ctx.newSession({ parentSession, withSession: async (next) => { await next.sendUserMessage(kickoff); } });
				if (cancelled) fail("the new session was cancelled");
			} catch (error) {
				fail((error as Error).message);
			} finally {
				// Cancelled or failed: resume here. After a switch pi is stale (throws): the new session has its own inbox.
				try {
					pi.events.emit("cloz:reports", { paused: false });
				} catch {}
				settled = undefined;
				cutting = false;
			}
		},
	});
}
