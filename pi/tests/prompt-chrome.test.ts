import assert from "node:assert/strict";
import test from "node:test";
import { CURSOR_MARKER, visibleWidth } from "@earendil-works/pi-tui";
import { framePrompt, PROMPT_INDENT, type Fg } from "../lib/prompt-chrome.ts";
import { footerLine } from "../extensions/footer.ts";

const fg: Fg = (_r, t) => t;
const id = (s: string) => s;
const rule = (n: number) => "─".repeat(n);
const frame = (rows: string[], width: number, mode?: "NORMAL" | "INSERT" | "VISUAL", menu = 0) =>
	framePrompt([rule(width - PROMPT_INDENT), ...rows, rule(width - PROMPT_INDENT)], width, { border: id, fg, mode, autocompleteHeight: menu });

test("arrow on first row, indent after, titled rule with petal", () => {
	const out = frame(["hello", "world"], 40, "INSERT");
	assert.match(out[0]!, /^─ ✿ waiting for input ─+ INSERT ─$/);
	assert.ok(out[1]!.startsWith("› hello"));
	assert.ok(out[2]!.startsWith("  world"));
	assert.ok(out.every((l) => visibleWidth(l) === 40));
});

test("mode label per mode; none when Vim off", () => {
	for (const m of ["NORMAL", "INSERT", "VISUAL"] as const) assert.match(frame(["x"], 40, m)[0]!, new RegExp(` ${m} ─$`));
	assert.doesNotMatch(frame(["x"], 40)[0]!, /NORMAL|INSERT|VISUAL/);
});

test("wide grapheme and cursor marker keep width", () => {
	const out = frame(["日本語" + CURSOR_MARKER + "😀"], 30, "NORMAL");
	assert.ok(out.every((l) => visibleWidth(l) === 30));
	assert.ok(out[1]!.includes(CURSOR_MARKER));
});

test("narrow width 20 does not throw; autocomplete rows indented", () => {
	assert.doesNotThrow(() => frame(["a long line that needs clipping"], 20, "VISUAL"));
	const out = frame(["a", "menu1", "menu2"].slice(0, 1), 20, "INSERT");
	assert.ok(out.every((l) => visibleWidth(l) === 20));
	const m = framePrompt([rule(18), "a", rule(18), "menu"], 20, { border: id, fg, autocompleteHeight: 1 });
	assert.equal(m[3], "  menu" + " ".repeat(14));
});

test("footer line: cwd, branch, usage, model; fits width", () => {
	const l = footerLine(60, { cwd: "cloz-crew", branch: "main", model: "claude-x", statuses: ["5h 3%"] }, id);
	assert.equal(visibleWidth(l), 60);
	assert.match(l, /^cloz-crew \(main\) +5h 3% · claude-x$/);
	assert.ok(visibleWidth(footerLine(10, { cwd: "cloz-crew", branch: "main", model: "m", statuses: [] }, id)) <= 10);
});
