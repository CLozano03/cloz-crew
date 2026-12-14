import { test } from "node:test";
import assert from "node:assert/strict";
import { truncateOutput } from "../lib/truncate-output.ts";

const note = (l: number, b: number) => `NOTE ${l} ${b}`;
test("short output is untouched", () => {
	const r = truncateOutput("a\nb\nc", 10, 1000, note);
	assert.equal(r.cut, false);
	assert.equal(r.text, "a\nb\nc");
});
test("long output keeps head and tail, drops the middle", () => {
	const text = Array.from({ length: 1000 }, (_, i) => `line${i}`).join("\n");
	const r = truncateOutput(text, 30, 100000, note);
	assert.equal(r.cut, true);
	assert.ok(r.text.includes("line0") && r.text.includes("line999") && r.text.includes("NOTE 1000"));
	assert.ok(!r.text.includes("line500"));
	assert.ok(r.text.split("\n").length <= 35);
});
test("few huge lines are cut by bytes", () => {
	const r = truncateOutput("x".repeat(100000), 200, 1000, note);
	assert.equal(r.cut, true);
	assert.ok(Buffer.byteLength(r.text) < 1200);
});
