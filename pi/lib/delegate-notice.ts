// When to tell the orchestrator to delegate. It only counts and advises, never blocks. Pure so it can be tested without pi.
import { readdirSync } from "node:fs";

export type Limits = { calls: number; context: number }; // 0 = off
export type Call = { tool: string; command?: string; failed?: boolean; output?: string };
export type Notice = { reason: "streak" | "context"; n: number };
export type Outcome = Notice & { delegated: boolean };
export type State = { calls: number; streakSent: boolean; contextSent: boolean; pending: (Notice & { left: number })[] };

const FOLLOW = 5; // calls after a notice in which a delegation still counts as following it
const OWN = new Set(["read", "grep", "find", "ls", "bash", "edit", "write", "bg_run"]);
// Prefixes a command may carry: env assignments and `timeout`.
const PRE = String.raw`(?:[A-Z_]+=\S+\s+|timeout(?:\s+(?:-[ks]\s+\S+|-\S+))*\s+\d\S*\s+)*`;
// Every scripts/<name>.sh is installed as cloz-<name>, so a relative path to one of them is a cloz command too.
const SCRIPTS = readdirSync(new URL("../../scripts/", import.meta.url)).flatMap((f) => (f.endsWith(".sh") ? [f.slice(0, -3)] : [])).join("|");
// shortcut: judged by the first command of the line, so `cloz-status && grep x` does not count.
const CLOZ = new RegExp(String.raw`^\s*(?:cd\s+[^;&|\n]+(?:&&|;|\n)\s*)?${PRE}(?:cloz-[\w-]+|(?:bash\s+)?(?:\S*cloz\S*\/scripts\/\S+|(?:\.\/)?scripts\/(?:${SCRIPTS}))\.sh(?!\S))`);
// Captures the program and its first argument.
const SPAWN = new RegExp(String.raw`(?:^|[;&|(\n])\s*${PRE}(cloz-spawn|cloz-queue|(?:bash\s+)?\S*\/spawn\.sh)[ \t]+(\S+)`, "g");

/** A worker spawned (or queued, exit 4). */
export function isDelegation(c: Call): boolean {
	if (c.tool !== "bash" || (c.failed && !/exited with code 4\b/.test(c.output ?? ""))) return false;
	const launched = /^launched /m.test(c.output ?? ""); // queue.sh drain prints it per worker started
	return [...(c.command ?? "").matchAll(SPAWN)].some(([, program, arg]) => {
		if (program === "cloz-queue") return arg === "drain" && launched;
		return arg === "--drain" ? launched : arg !== "--queue" && arg !== "--help";
	});
}

export const fresh = (): State => ({ calls: 0, streakSent: false, contextSent: false, pending: [] });
/** The run restarts; the context notice only rearms when the context falls below its limit. */
export const humanWrote = (s: State): State => ({ ...s, calls: 0, streakSent: false });

/** One finished tool call, with the context size after it (null/undefined = unknown). */
export function step(s: State, call: Call, tokens: number | null | undefined, limits: Limits): { state: State; notices: Notice[]; done: Outcome[] } {
	const delegated = isDelegation(call);
	const done: Outcome[] = [];
	const pending: State["pending"] = [];
	for (const { left, ...p } of s.pending) {
		if (delegated || left <= 1) done.push({ ...p, delegated });
		else pending.push({ ...p, left: left - 1 });
	}
	let state: State = { ...s, pending };
	if (delegated) state = humanWrote(state);
	else if (OWN.has(call.tool) && !(call.tool === "bash" && CLOZ.test(call.command ?? ""))) state.calls++;

	const notices: Notice[] = [];
	if (limits.calls > 0 && !state.streakSent && state.calls >= limits.calls) {
		state.streakSent = true;
		notices.push({ reason: "streak", n: state.calls });
	}
	if (limits.context > 0 && tokens != null) {
		if (tokens < limits.context) state.contextSent = false;
		else if (!state.contextSent) {
			state.contextSent = true;
			notices.push({ reason: "context", n: tokens });
		}
	}
	state.pending = [...pending, ...notices.map((n) => ({ ...n, left: FOLLOW }))];
	return { state, notices, done };
}

/** One line: what was reached, then the advice. Handing over a half-done task costs more than finishing it. */
export const text = (notices: Notice[]): string =>
	`${notices.map((n) => (n.reason === "streak" ? `${n.n} own tool calls in a row` : `Context is at ${n.n} tokens`)).join("; ")}. ` +
	"Not an order to hand over the current task: if it is nearly done or needs what you already read, finish it yourself. " +
	`Delegate only a separate block not started yet (cloz-spawn; explore if read-only)${notices.some((n) => n.reason === "context") ? "; /corte if the topic is closed" : ""}.`;
