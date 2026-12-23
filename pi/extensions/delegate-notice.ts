/**
 * Notice to delegate, for the ORCHESTRATOR only (same mark as guard.ts; workers skipped). Rules: lib/delegate-notice.ts.
 * Sent as a steer without triggerTurn: it lands during the running turn and never starts one, never blocks.
 * Each one is logged as delegate.notice (reason, n, delegated within the next 5 calls) once that is known.
 */
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { clozLimit } from "../lib/cloz-limit.ts";
import { fresh, humanWrote, type Outcome, step, text } from "../lib/delegate-notice.ts";
import { ORCH_MARK } from "./guard.ts";

const EMIT = join(dirname(fileURLToPath(import.meta.url)), "..", "..", "scripts", "emit.sh");

export default function delegateNotice(pi: ExtensionAPI): void {
	if (process.env.CLOZ_WORKER === "1") return;
	const limits = { calls: clozLimit("CLOZ_DELEGATE_AFTER", "DELEGATE_AFTER", 20), context: clozLimit("CLOZ_DELEGATE_CONTEXT", "DELEGATE_CONTEXT", 80_000) };
	let orchestrator = false;
	let state = fresh();
	const log = async (ctx: ExtensionContext, done: Outcome[]) => {
		for (const d of done) await pi.exec("bash", [EMIT, "delegate.notice", `reason=${d.reason}`, `n=${d.n}`, `delegated=${d.delegated ? 1 : 0}`], { cwd: ctx.cwd, timeout: 5000 });
	};

	pi.on("session_start", async (_event, ctx) => {
		state = fresh();
		orchestrator = ORCH_MARK.test(JSON.stringify(ctx.sessionManager.getEntries()));
	});
	pi.on("input", async (event) => {
		if (ORCH_MARK.test(event.text)) orchestrator = true;
		if (event.source !== "extension") state = humanWrote(state);
		return { action: "continue" as const };
	});
	pi.on("tool_result", async (event, ctx) => {
		const input = event.input as { command?: string; path?: string };
		if ((event.toolName === "bash" && ORCH_MARK.test(input.command ?? "")) || (event.toolName === "read" && ORCH_MARK.test(input.path ?? ""))) orchestrator = true;
		if (!orchestrator) return;
		const output = event.content.map((c) => (c.type === "text" ? c.text : "")).join("\n");
		const r = step(state, { tool: event.toolName, command: input.command, failed: event.isError, output }, ctx.getContextUsage()?.tokens, limits);
		state = r.state;
		if (r.notices.length) pi.sendMessage({ customType: "cloz-delegate", content: text(r.notices), display: true }, { deliverAs: "steer" });
		await log(ctx, r.done);
	});
	// a notice still waiting for its 5 calls is recorded as not followed
	pi.on("session_shutdown", async (_event, ctx) => {
		const left = state.pending.map(({ reason, n }) => ({ reason, n, delegated: false }));
		state = fresh();
		await log(ctx, left);
	});
}
