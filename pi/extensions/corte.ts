// `/corte`: the human replaces the orchestrator session with a fresh one that starts from a short summary. Never automatic, never in workers.
import { execFileSync } from "node:child_process";
import { readFileSync, statSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { kickoffPrompt, relayPrompt, summaryError } from "../lib/corte.ts";
import { ORCH_MARK } from "./guard.ts";

const START_SECONDS = 10;
const repo = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

/** The state dir of the project at cwd, via the same lib.sh every cloz script uses. Throws outside a git repo. */
const stateDir = (cwd: string): string =>
	execFileSync("bash", ["-c", `. "${join(repo, "scripts", "lib.sh")}"; printf %s "$CLOZ_DIR"`], { cwd, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] }).trim();

type Task = { id: string; status: string; command: string };

/** The running pi-background-tasks tasks (its EventBus API). Rejects when the list cannot be obtained: unknown is not none. */
function runningTasks(pi: ExtensionAPI): Promise<Task[]> {
	const id = `corte-${Date.now()}`;
	return new Promise((done, fail) => {
		const timer = setTimeout(() => (off(), fail(new Error("no answer from pi-background-tasks"))), 2000);
		const off = pi.events.on("pi-background-tasks:response:v1", (data) => {
			const r = data as { request_id: string; ok: boolean; error?: string; result?: { tasks: Task[] } };
			if (r.request_id !== id) return;
			clearTimeout(timer);
			off();
			if (r.ok) done(r.result!.tasks.filter((t) => t.status === "running"));
			else fail(new Error(r.error));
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
			if (cutting) return ctx.ui.notify("/corte is already running", "warning");
			cutting = true;
			const fail = (reason: string) => ctx.ui.notify(`/corte: session unchanged, ${reason}`, "error");
			// crew-inbox stops taking new reports and hands back the one in hand; absent = no promise.
			const reports: { paused: boolean; idle?: Promise<void> } = { paused: true };
			try {
				pi.events.emit("cloz:reports", reports);
				const slow = setTimeout(() => ctx.ui.notify("/corte: waiting for the report in progress", "info"), 500);
				await reports.idle;
				clearTimeout(slow);
				const dir = stateDir(ctx.cwd);
				const confirmed = new Set<string>();
				/**
				 * Asks about running tasks not confirmed yet, or about going on blind. False = the human said no.
				 * A turn may start while a question is open, so every answer leads to idle and a new listing.
				 */
				const mayKill = async () => {
					let blind = false;
					for (;;) {
						await ctx.waitForIdle();
						let tasks: Task[];
						try {
							tasks = await runningTasks(pi);
						} catch (error) {
							if (blind) return true;
							blind = await ctx.ui.confirm("Cannot list background tasks, and the cut kills any that run. Continue?", (error as Error).message);
							if (!blind) return false;
							continue;
						}
						const unseen = tasks.filter((t) => !confirmed.has(t.id));
						if (!unseen.length) return true;
						if (!(await ctx.ui.confirm("The cut kills these background tasks. Continue?", unseen.map((t) => t.command).join("\n")))) return false;
						for (const t of unseen) confirmed.add(t.id);
					}
				};
				if (!(await mayKill())) return;
				const path = join(dir, "relevo.md");
				const askedAt = Date.now() - 50; // file mtimes use a coarser clock and can trail Date.now()
				// Not waitForIdle: it can resolve before the run that sendUserMessage starts has begun.
				// A prompt Pi rejects (no model, expired login) never settles: idle for this long means it never started.
				let watch: ReturnType<typeof setInterval> | undefined;
				const turn = new Promise<"done" | "aborted" | "never started">((done) => {
					let idle = 0;
					settled = (aborted) => done(aborted ? "aborted" : "done");
					watch = setInterval(() => {
						idle = ctx.isIdle() ? idle + 1 : 0;
						if (idle >= START_SECONDS) done("never started");
					}, 1000);
				});
				try {
					// crew-inbox moves to the strong model: a routine DONE may have left the cheap one. Absent = nothing to wait for.
					const model: { ctx: typeof ctx; done?: Promise<void> } = { ctx };
					pi.events.emit("cloz:cut", model);
					await model.done;
					pi.sendUserMessage(relayPrompt(path, join(repo, "skills", "cloz-handoff", "SKILL.md")));
					const outcome = await turn;
					if (outcome !== "done") return fail(`the summary turn ${outcome === "aborted" ? "was aborted" : outcome}`);
				} finally {
					clearInterval(watch);
				}
				await ctx.waitForIdle();
				const error = summaryError(summary(path), askedAt);
				if (error) return fail(`bad summary ${path}: ${error}`);
				const parentSession = ctx.sessionManager.getSessionFile();
				let kickoff = kickoffPrompt(path, join(dir, "prefs.md"), parentSession);
				// Keeps the guard's orchestrator write rule on in the new session.
				if (ORCH_MARK.test(JSON.stringify(ctx.sessionManager.getEntries()))) kickoff += ` You are the orchestrator: follow ${join(repo, "skills", "cloz-orchestrate", "SKILL.md")}.`;
				if (!(await mayKill())) return;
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
