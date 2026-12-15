import { test } from "node:test";
import assert from "node:assert/strict";
import { QuestionnaireView } from "../lib/vendor/gentle-pi/questionnaire/questionnaire-view.ts";
import { compactRows } from "../lib/questionnaire-limits.ts";

const theme = { fg: (_c: string, t: string) => t, bold: (t: string) => t } as never;
const long = Array.from({ length: 80 }, (_, i) => `line ${i}`).join("\n");
const questions = [{ header: "h", question: "¿Apruebo?", options: [{ label: "a", description: "uno", preview: long }, { label: "b", description: "dos" }] }];

test("form with a long preview leaves at least 40% of a 50-row terminal for the chat", () => {
	const rows = 50;
	const view = new QuestionnaireView({ questions, theme, rows: () => compactRows(rows) } as never);
	const lines = view.render(120);
	assert.ok(lines.length + 2 <= rows * 0.6, `form is ${lines.length + 2} rows`); // +2 borders
});
test("compactRows never drops below 14", () => assert.equal(compactRows(10), 14));
