import { test } from "node:test";
import assert from "node:assert/strict";
import guard from "../extensions/guard.ts";

// Result shape of @juicesharp/rpiv-ask-user-question 2.16.0 (tool/response-envelope.ts).
const Q = "Mientras se juegan las partidas de prueba, ¿qué estará pasando en tu PC?";
const typed = (answer: string, question = Q, questionIndex = 0) => ({ questionIndex, question, kind: "custom", answer });
const chosen = (answer: string, questionIndex = 0) => ({ questionIndex, question: Q, kind: "option", answer });
const form = (answers: object[], extra: object = {}) => ({
	toolName: "ask_user_question",
	isError: false,
	content: [{ type: "text", text: `User has answered your questions: "${Q}"="x". You can now continue with the user's answers in mind.` }],
	details: { answers, cancelled: false, ...extra },
});

function session() {
	const on: Record<string, any> = {};
	const before = process.env.CLOZ_WORKER;
	delete process.env.CLOZ_WORKER;
	guard({ on: (name: string, h: unknown) => { on[name] = h; }, events: { emit() {} } } as any);
	if (before !== undefined) process.env.CLOZ_WORKER = before;
	return {
		answer: async (event: ReturnType<typeof form>) => (await on.tool_result(event))?.content as { type: string; text: string }[] | undefined,
		approves: async () => !(await on.tool_call({ toolName: "bash", input: { command: "cloz-phase approve spec" } }, { cwd: "/r", hasUI: false }))?.block,
	};
}
const reminder = async (event: ReturnType<typeof form>) => (await session().answer(event))?.at(-1)?.text;

test("the reported case: the reminder is added and the human's text is unchanged", async () => {
	const event = form([typed("como hace stockfish para esto? tiene partidas ade prueba?")]);
	const content = await session().answer(event);
	assert.equal(content?.length, 2);
	assert.deepEqual(content![0], event.content[0]);
	assert.match(content![1].text, /end your turn/);
	assert.ok(content![1].text.includes(Q));
});

test("a `?` or a leading Spanish or English question word reads as a question", async () => {
	for (const a of ["tiene partidas?", "¿y esto", "como lo hace stockfish", "Qué es un bench", "por que no", "How does it work", "what is bench", "can we skip it"]) assert.ok(await reminder(form([typed(a)])), a);
	for (const a of ["nada, estará libre", "queda libre", "whatever you prefer", "do it", "comodidad"]) assert.equal(await reminder(form([typed(a)])), undefined, a);
});

test("an agreement that starts with a question word is not a question, unless it has `?`", async () => {
	for (const a of ["que sí", "que si, dale", "Que no", "como quieras", "como prefieras", "como veas", "que sea el primero"]) assert.equal(await reminder(form([typed(a)])), undefined, a);
	for (const a of ["que hace X", "como quieres que lo pruebe", "que significa bench", "que sí?", "como quieras, ¿y el otro?"]) assert.ok(await reminder(form([typed(a)])), a);
});

test("chosen options never add it, whatever `?` the label or the question has", async () => {
	assert.equal(await reminder(form([chosen("¿Seguir jugando?")])), undefined);
	assert.equal(await reminder(form([{ questionIndex: 0, question: Q, kind: "multi", answer: null, selected: ["why?"] }])), undefined);
});

test("several questions: only the typed question is named, the other answers still count", async () => {
	const s = session();
	const text = (await s.answer(form([chosen("Nada"), typed("what is bench?", "Which positions?", 1)])))!.at(-1)!.text;
	assert.ok(text.includes('"Which positions?"') && !text.includes(Q));
	assert.match(text, /other answers/);
	assert.ok(await s.approves());
});

test("typed text in multi-select, option notes and the global note counts as typed", async () => {
	assert.ok(await reminder(form([{ questionIndex: 0, question: Q, kind: "multi", selected: ["A"], answer: "y B?" }])));
	assert.ok(await reminder(form([{ ...chosen("Nada"), notes: "como se mide?" }])));
	assert.ok(await reminder(form([], { globalNote: "why this?" })));
});

test("a form answered only with a typed question, or cancelled, is not an approval", async () => {
	const s = session();
	await s.answer(form([chosen("Approve")]));
	await s.answer(form([typed("what changes?")])); // also withdraws the earlier unused answer
	assert.ok(!(await s.approves()));
	await s.answer(form([], { globalNote: "why?" }));
	assert.ok(!(await s.approves()));
	await s.answer(form([], { cancelled: true }));
	assert.ok(!(await s.approves()));
	await s.answer(form([typed("approve")]));
	assert.ok(await s.approves());
});
