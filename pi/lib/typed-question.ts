// A question typed into an ask_user_question form (@juicesharp/rpiv-ask-user-question result `details`).
interface Answer { question: string; kind: string; answer: string | null; selected?: string[]; notes?: string }
export interface FormDetails { answers?: Answer[]; cancelled?: boolean; globalNote?: string }

// shortcut: word lists; extend AGREEMENT if a yes/no reads as a question, WORDS if questions slip by.
const AGREEMENT = /^[\s¡"'(]*(que (s[ií]|no|vale|sea)|como (quieras|quiera|prefieras|prefiera|gustes|veas|digas|sea))(?![\p{L}\p{N}_])/iu;
const WORDS = /^[\s¡"'(]*(como|cómo|que|qué|por qu[eé]|cuando|cuándo|donde|dónde|quien|quién|cual|cuál|cuales|cuáles|cuanto|cuánto|cuantos|cuántos|puedo|puedes|se puede|hay|how|what|why|when|where|who|which|can|could|would|should|is|are|does|do (i|we|you|they))(?![\p{L}\p{N}_.])/iu;
const isQuestion = (text: string | null | undefined): boolean => !!text && (/[?¿]/.test(text) || (WORDS.test(text) && !AGREEMENT.test(text)));

/** What to add to the form's result, and whether the human answered anything (what the approval gate counts). */
export function readForm(details: FormDetails | undefined): { reminder?: string; answered: boolean } {
	if (!details?.answers || details.cancelled) return { answered: false };
	const asked: string[] = [];
	let answered = false;
	for (const a of details.answers) {
		const typed = a.kind === "option" ? undefined : a.answer; // the label of a chosen option is never typed text
		if (isQuestion(typed) || isQuestion(a.notes)) asked.push(`"${a.question}"`);
		if (a.kind === "option" || a.selected?.length || (typed && !isQuestion(typed))) answered = true;
	}
	if (isQuestion(details.globalNote)) asked.push("the global note");
	else if (details.globalNote) answered = true;
	if (!asked.length) return { answered };
	return { answered, reminder: `Reminder: the human typed a question (${asked.join(", ")}). Answer all of it and end your turn: no form until they reply.${answered ? " The other answers still count." : ""}` };
}
