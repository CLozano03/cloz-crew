import { test } from "node:test";
import assert from "node:assert/strict";
import formHeight from "../extensions/form-height.ts";

// The cap @juicesharp/rpiv-ask-user-question 2.16.0 applies inline to the rows it sees (presentation.ts).
const cap = (rows: number) => Math.min(rows, Math.max(12, Math.floor(rows * 0.7)));

function open(rows: number, options: object | undefined, toolName = "ask_user_question") {
	let onToolCall: any;
	formHeight({ on: (_: string, h: unknown) => { onToolCall = h; } } as any);
	const tui = { rows, terminal: { get rows() { return tui.rows; }, columns: 80 }, seen: () => tui.rows };
	let got: any;
	const ui = { custom: (factory: any, _options?: object) => factory(tui, "theme", "keys", "done") };
	onToolCall({ toolName }, { ui });
	onToolCall({ toolName }, { ui }); // a second form must not shrink it again
	ui.custom((t: any) => { got = t; }, options);
	return { got, tui };
}
const question = { overlay: false, blocked: { kind: "question" } };

test("the inline form takes about half the terminal, and follows a resize", () => {
	assert.equal(cap(open(40, question).got.terminal.rows), 20);
	assert.equal(cap(open(20, question).got.terminal.rows), 12); // the package's floor
	const { got, tui } = open(40, question);
	tui.rows = 60;
	assert.equal(cap(got.terminal.rows), 30);
	assert.equal(got.terminal.columns, 80);
	assert.equal(got.seen(), 60);
});

// The working loader takes 3 rows: at 80x20 they are the ones that hide the text above the form.
test("the working loader is hidden only while the form is open", async () => {
	let onToolCall: any;
	formHeight({ on: (_: string, h: unknown) => { onToolCall = h; } } as any);
	const shown: boolean[] = [];
	let close: (v: string) => void = () => {};
	const ui = { setWorkingVisible: (v: boolean) => shown.push(v), custom: () => new Promise((r) => { close = r; }) };
	onToolCall({ toolName: "ask_user_question" }, { ui });
	const answer = (ui.custom as any)(() => ({}), question);
	assert.deepEqual(shown, [false]);
	close("yes");
	assert.equal(await answer, "yes");
	assert.deepEqual(shown, [false, true]);
});

test("overlays and other components keep the whole terminal", () => {
	assert.equal(open(40, { overlay: true, blocked: { kind: "question" } }).got.terminal.rows, 40);
	assert.equal(open(40, undefined).got.terminal.rows, 40);
	assert.equal(open(40, question, "bash").got.terminal.rows, 40);
});
