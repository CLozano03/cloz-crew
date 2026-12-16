// Readability limits for ask_user_question that the vendored schema does not enforce (its schema says "one-line
// explanation" but accepts any length). A 700-character `description` wraps to dozens of rows, pushes the options out of the
// terminal and the human sees an unreadable form (incident 2026-12-10, platform-packages). The extension rejects such a call
// with a message the model can act on: text goes in the message, detail goes in `preview` (which scrolls).
export const MAX_DESCRIPTION_LENGTH = 160;
export const MAX_QUESTION_LENGTH = 240;

interface LooseQuestionnaire { questions?: Array<{ question?: unknown; options?: Array<{ description?: unknown }> }> }

/** First readability problem as a sentence for the model, or undefined when the form is readable. */
export function readabilityError(params: unknown): string | undefined {
	const questions = (params as LooseQuestionnaire)?.questions;
	if (!Array.isArray(questions)) return undefined;
	const fix = "Write the full content (breakdown, ticket list, reasoning) as plain text in your message BEFORE this call, because the human sees your text and may not see long form fields. Keep the question to one sentence and each option description to one line; put per-option detail in `preview`.";
	for (const [qi, q] of questions.entries()) {
		const text = typeof q?.question === "string" ? q.question : "";
		if (text.length > MAX_QUESTION_LENGTH)
			return `Question ${qi + 1} is ${text.length} characters (max ${MAX_QUESTION_LENGTH}). ${fix}`;
		for (const [oi, o] of (q?.options ?? []).entries()) {
			const d = typeof o?.description === "string" ? o.description : "";
			if (d.length > MAX_DESCRIPTION_LENGTH)
				return `Option ${oi + 1} of question ${qi + 1} has a ${d.length}-character description (max ${MAX_DESCRIPTION_LENGTH}). ${fix}`;
		}
	}
	return undefined;
}

/** Rows the form may use: 60% of the terminal (min 14), so the model's text stays visible above it as a compact bottom panel. */
export function compactRows(terminalRows: number): number {
	return Math.max(14, Math.floor(terminalRows * 0.6));
}

export const MIN_CONTEXT_CHARS = 80;

/** Visible (non-thinking) assistant text since the last user message. Thinking is hidden from the human (incident 2026-12-16, platform-packages: ticket breakdown written only in thinking). */
export function visibleTextSinceUser(branch: Array<{ type?: string; message?: { role?: string; content?: unknown } }>): number {
	let chars = 0;
	for (const e of branch) {
		const m = e?.type === "message" ? e.message : undefined;
		if (m?.role === "user") chars = 0;
		else if (m?.role === "assistant" && Array.isArray(m.content))
			for (const b of m.content as Array<{ type?: string; text?: string }>) if (b?.type === "text") chars += (b.text ?? "").trim().length;
	}
	return chars;
}

export function noContextError(branch: Parameters<typeof visibleTextSinceUser>[0]): string | undefined {
	const n = visibleTextSinceUser(branch);
	return n >= MIN_CONTEXT_CHARS ? undefined : `You have written ${n} visible characters since the user's last message (thinking is hidden from the human). Print the content the human must read to decide (breakdown, list, spec, reasoning) as plain message text BEFORE this call, then call again.`;
}
