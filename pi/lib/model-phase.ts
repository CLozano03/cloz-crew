// Orchestrator model per phase: the expensive model thinks (human, failures, decisions, /corte), the cheap one handles routine
// DONE reports. Switching rewrites the prompt cache on the new model, so we only switch when the trigger kind changes.
// Pure so it can be tested without pi.

export type Phase = "think" | "routine";
export type Trigger = "human" | "cloz-report" | "cloz-dead" | "cloz-blocked" | "cloz-budget" | "cloz-heartbeat" | "cloz-queue" | "cloz-corte";

/** Which model the turn woken by this trigger should run on. */
export function phaseFor(trigger: Trigger, text = ""): Phase {
	// the queue line only says what was launched, unless it filed a decision
	if (trigger === "cloz-queue") return /decision filed/.test(text) ? "think" : "routine";
	if (trigger !== "cloz-report") return "think";
	// routine only for a positive DONE: a failed finish.sh carries no STATUS and needs thought
	return /^STATUS:\s*DONE/m.test(text) && !/NOTIFY HUMAN|decision filed|STATUS:\s*(FAIL|BLOCKED)|BLOCKED \(policy/.test(text) ? "routine" : "think";
}

/** Model id to switch to, or undefined to leave it alone. Never touches a model outside the pair (manual /model wins),
 *  and never downgrades a turn already running (a DONE steer landing while answering the human). */
export function target(phase: Phase, current: string | undefined, pair: { think: string; routine: string }, idle: boolean): string | undefined {
	if (!current || (current !== pair.think && current !== pair.routine)) return undefined;
	if (phase === "routine" && !idle) return undefined;
	const want = pair[phase];
	return want === current ? undefined : want;
}
