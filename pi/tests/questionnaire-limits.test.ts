import { test } from "node:test";
import assert from "node:assert/strict";
import { MAX_DESCRIPTION_LENGTH, MAX_QUESTION_LENGTH, readabilityError } from "../lib/questionnaire-limits.ts";

const form = (question: string, description: string) => ({ questions: [{ question, header: "h", options: [{ label: "a", description }, { label: "b", description: "ok" }] }] });

test("short question and descriptions pass", () => {
	assert.equal(readabilityError(form("¿Apruebo?", "una línea")), undefined);
});
test("limits are inclusive", () => {
	assert.equal(readabilityError(form("q".repeat(MAX_QUESTION_LENGTH), "d".repeat(MAX_DESCRIPTION_LENGTH))), undefined);
});
test("the 700-character breakdown from the incident is rejected, naming the fix", () => {
	const msg = readabilityError(form("¿Apruebo este desglose?", "x".repeat(700)));
	assert.match(msg ?? "", /Option 1 of question 1 has a 700-character description/);
	assert.match(msg ?? "", /plain text in your message BEFORE/);
	assert.match(msg ?? "", /preview/);
});
test("a very long question is rejected", () => {
	assert.match(readabilityError(form("q".repeat(MAX_QUESTION_LENGTH + 1), "ok")) ?? "", /Question 1 is 241 characters/);
});
test("a long preview is fine (it scrolls)", () => {
	const f = form("¿ok?", "ok"); (f.questions[0]!.options[0] as { preview?: string }).preview = "p".repeat(5000);
	assert.equal(readabilityError(f), undefined);
});
test("malformed input never throws", () => {
	for (const bad of [undefined, null, {}, { questions: "x" }, { questions: [null] }]) assert.equal(readabilityError(bad), undefined);
});
