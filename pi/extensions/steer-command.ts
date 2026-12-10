/**
 * `/steer <id> [--now|--after] <text>` for the human in the ORCHESTRATOR (skipped in workers). Calls send.sh and reports
 * queue/ack through ctx.ui.notify only: local lines, never part of the model context (zero tokens). See docs/STEERING.md.
 */
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { Type } from "typebox";

const SCRIPTS = join(dirname(fileURLToPath(import.meta.url)), "..", "..", "scripts");
const ACK_TIMEOUT_MS = 30_000;
// A message typed while one tool has run longer than this interrupts it (0 = never, plain pi steer). Shorter tools just finish.
const INTERRUPT_AFTER_MS = Number(process.env.CLOZ_INTERRUPT_S ?? 10) * 1000;

export default function steerCommand(pi: ExtensionAPI): void {
	if (process.env.CLOZ_WORKER === "1") return;
	let dir = "";
	const resolve = async (cwd: string) => {
		if (dir) return dir;
		const p = await pi.exec("bash", ["-c", `cd "$1" && . "$2/lib.sh" >/dev/null 2>&1 && printf %s "$CLOZ_DIR"`, "_", cwd, SCRIPTS]);
		return (dir = p.code === 0 ? p.stdout.trim() : "");
	};
	pi.on("session_start", async (_e, ctx) => void (await resolve(ctx.cwd)));

	// Natural talk to workers: the model calls this tool; no skill or bash needed.
	pi.registerTool({
		name: "cloz_send",
		label: "Message worker",
		description:
			"Send a short message to a running worker (id as printed by cloz-spawn, e.g. w1). mode steer (default): lands after its current tool, non-destructive. after: when it finishes its turn. now: ABORTS its running tool, use only to stop a wrong path. Long content goes in a file; send the path.",
		promptSnippet: "cloz_send: message a running worker (steer | after | now)",
		promptGuidelines: ["When the human says to tell, correct or redirect a worker, call cloz_send with the worker id; do not use cloz-send via bash."],
		parameters: Type.Object({
			id: Type.String(),
			text: Type.String(),
			mode: Type.Optional(Type.Union([Type.Literal("steer"), Type.Literal("after"), Type.Literal("now")])),
		}),
		async execute(_id, p, _signal, _u, ctx) {
			const flag = p.mode === "now" || p.mode === "after" ? [`--${p.mode}`] : [];
			const r = await pi.exec("bash", [join(SCRIPTS, "send.sh"), ...flag, p.id, p.text], { cwd: ctx.cwd, timeout: 15_000 });
			const out = (r.stdout + r.stderr).trim() || `exit ${r.code}`;
			return { content: [{ type: "text", text: r.code === 0 ? out : `failed: ${out}` }], details: {} };
		},
	});

	// Natural talk to the orchestrator: typing while a long tool runs interrupts it and delivers the message now.
	const running = new Map<string, { name: string; t0: number }>();
	let resume: string | undefined;
	pi.on("tool_execution_start", (e) => void running.set(e.toolCallId, { name: e.toolName, t0: Date.now() }));
	pi.on("tool_execution_end", (e) => void running.delete(e.toolCallId));
	pi.on("input", (e, ctx) => {
		if (e.source !== "interactive" || e.streamingBehavior !== "steer" || !INTERRUPT_AFTER_MS || e.text.startsWith("/")) return { action: "continue" as const };
		const long = [...running.values()].find((t) => Date.now() - t.t0 > INTERRUPT_AFTER_MS);
		if (!long) return { action: "continue" as const };
		resume = `[you were interrupted: ${long.name} had been running ${Math.round((Date.now() - long.t0) / 1000)}s] ${e.text}`;
		ctx.ui.notify(`↯ interrupting ${long.name} to deliver your message`, "info");
		ctx.abort();
		return { action: "handled" as const };
	});
	pi.on("agent_settled", () => {
		if (!resume) return;
		const text = resume;
		resume = undefined;
		pi.sendUserMessage(text);
	});

	pi.registerCommand("steer", {
		description: "Message a live worker: /steer <id> [--now|--after] <text>",
		getArgumentCompletions: (prefix: string) => {
			if (/\s/.test(prefix.trimStart())) return null;
			try {
				const ids = readdirSync(join(dir, "panes")).filter((i) => i.startsWith(prefix));
				return ids.length ? ids.map((i) => ({ value: i, label: i })) : null;
			} catch {
				return null;
			}
		},
		handler: async (args, ctx) => {
			const words = args.trim().split(/\s+/);
			const id = words.shift() ?? "";
			const flag = words[0] === "--now" || words[0] === "--after" ? [words.shift()!] : [];
			const text = words.join(" ");
			if (!id || !text) return void ctx.ui.notify("usage: /steer <id> [--now|--after] <text>", "warning");
			const base = await resolve(ctx.cwd);
			const r = await pi.exec("bash", [join(SCRIPTS, "send.sh"), ...flag, id, text], { cwd: ctx.cwd, timeout: 15_000 });
			if (r.code !== 0) return void ctx.ui.notify(`✗ ${id}: ${(r.stderr || r.stdout).trim()}`, "error");
			const queued = /^queued (\S+)/m.exec(r.stdout)?.[1];
			ctx.ui.notify(`→ ${id}: "${text}" (${queued ? "queued" : "sent via pane"})`, "info");
			if (!queued || !base) return;
			const ack = join(base, "steer", id, "done", queued.replace(/\.md$/, ".ack"));
			const t0 = Date.now();
			const iv = setInterval(() => {
				if (existsSync(ack)) {
					clearInterval(iv);
					const s = Math.max(0, Math.round((Number(readFileSync(ack, "utf8")) - Number(queued.split("-")[0])) / 1000));
					ctx.ui.notify(`✓ ${id} received in ${s}s`, "info");
				} else if (Date.now() - t0 > ACK_TIMEOUT_MS) {
					clearInterval(iv);
					ctx.ui.notify(`⚠ ${id} did not ack (worker busy in a long tool or dead)`, "warning");
				}
			}, 1000);
			iv.unref?.();
		},
	});
}
