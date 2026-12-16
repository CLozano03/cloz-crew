// Context rotation for a long-lived orchestrator session: when context passes a threshold, the agent writes a short handoff
// file, then pi opens a fresh session that reads only that file. The decision is pure so it can be tested without pi.

export type RotateState = "idle" | "awaiting-relevo" | "failed";
export type RotateAction = "none" | "ask-relevo" | "rotate" | "give-up";

export interface RotateInput {
	state: RotateState;
	tokens: number | null | undefined; // ctx.getContextUsage()?.tokens
	threshold: number; // 0 or negative = disabled
	relevoFresh: boolean; // the handoff file was written after we asked, and is not empty
}

/** Called on every agent_settled. One step per call, never a loop: a failed handoff stops until a new session starts. */
export function decide(i: RotateInput): { action: RotateAction; next: RotateState } {
	if (i.threshold <= 0) return { action: "none", next: i.state };
	if (i.state === "failed") return { action: "none", next: "failed" };
	if (i.state === "awaiting-relevo") {
		return i.relevoFresh ? { action: "rotate", next: "idle" } : { action: "give-up", next: "failed" };
	}
	if (i.tokens != null && i.tokens >= i.threshold) return { action: "ask-relevo", next: "awaiting-relevo" };
	return { action: "none", next: "idle" };
}

export const relevoPrompt = (path: string): string =>
	`Context is nearly full, so this session will be replaced. Write ${path} now (overwrite, max 40 lines, no prose): ` +
	`tasks in flight (id, worker, status), what we wait for and from whom, open decisions (each with options and the human's stated arguments), preferences or constraints the human stated this session (one line each, with why), the exact next step, and paths to ` +
	`any long files. Do not paste file contents. Then stop; do not do anything else.`;

export const kickoffPrompt = (path: string): string =>
	`You are the continuation of a previous orchestrator session that was rotated to free context. Read ${path} first, then run ` +
	`\`cloz-decide list\`. Do not reread old reports or diffs; trust the handoff and the files it points to. Continue from "next step".`;
