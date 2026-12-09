import assert from "node:assert/strict";
import test from "node:test";
import { CURSOR_MARKER, visibleWidth } from "@earendil-works/pi-tui";
import { framePrompt, PROMPT_INDENT, type Fg } from "../lib/prompt-chrome.ts";
import { usagePanel, UsagePanel } from "../lib/usage-panel.ts";
import { contextLabel, headerLine, formatTokens, totalsLabel } from "../extensions/footer.ts";

const fg: Fg = (_r, t) => t;
const id = (s: string) => s;
const rule = (n: number) => "─".repeat(n);
const frame = (rows: string[], width: number, mode?: "NORMAL" | "INSERT" | "VISUAL", menu = 0) =>
	framePrompt([rule(width - PROMPT_INDENT), ...rows, rule(width - PROMPT_INDENT)], width, { border: id, fg, mode, autocompleteHeight: menu });

test("arrow on first row, indent after, titled rule, no petal", () => {
	const out = frame(["hello", "world"], 40, "INSERT");
	assert.match(out[0]!, /^─ waiting for input ─+ INSERT ─$/);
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

test("header line: cwd, branch, usage, model; fits width", () => {
	const l = headerLine(60, { cwd: "cloz-crew", branch: "main", model: "claude-x", statuses: ["5h 3%"] }, id);
	assert.equal(visibleWidth(l), 60);
	assert.match(l, /^cloz-crew \(main\) +5h 3% · claude-x$/);
	assert.ok(visibleWidth(headerLine(10, { cwd: "cloz-crew", branch: "main", model: "m", statuses: [] }, id)) <= 10);
});

test("title follows agent state; mode stays right-aligned", () => {
	const idle = framePrompt([rule(36), "x", rule(36)], 40, { border: id, fg, mode: "INSERT" });
	const busy = framePrompt([rule(36), "x", rule(36)], 40, { border: id, fg, mode: "INSERT", working: true });
	assert.match(idle[0]!, /^─ waiting for input ─+ INSERT ─$/);
	assert.match(busy[0]!, /^─ working ─+ INSERT ─$/);
	assert.equal(visibleWidth(busy[0]!), 40);
});

test("formatTokens compacts like pi's footer", () => {
	assert.deepEqual([999, 1500, 31200, 999999, 1_000_000, 12_000_000].map(formatTokens), ["999", "1.5k", "31k", "1000k", "1.0M", "12M"]);
});

test("contextLabel: known, unknown, thresholds", () => {
	const roles: string[] = [];
	const f = (r: string, s: string) => (roles.push(r), s);
	assert.equal(contextLabel({ tokens: 31200, contextWindow: 1_000_000, percent: 3.12 }, f), "31k/1.0M (3.1%)");
	assert.equal(contextLabel({ tokens: null, contextWindow: 200000, percent: null }, f), "?/200k");
	contextLabel({ tokens: 150000, contextWindow: 200000, percent: 75 }, f);
	contextLabel({ tokens: 190000, contextWindow: 200000, percent: 95 }, f);
	assert.deepEqual(roles, ["dim", "dim", "warning", "error"]);
});

test("totalsLabel omits zeros", () => {
	assert.equal(totalsLabel({ input: 12000, output: 800, cost: 0.1234 }), "↑12k ↓800 $0.123");
	assert.equal(totalsLabel({ input: 0, output: 0, cost: 0 }), "");
});

test("footer line with context and totals fits width; narrow does not throw", () => {
	const parts = { cwd: "cloz-crew", branch: "main", model: "claude-x", statuses: ["5h 3%"], totals: "↑12k ↓800", context: "31k/1.0M (3.1%)" };
	const l = headerLine(80, parts, id);
	assert.equal(visibleWidth(l), 80);
	assert.match(l, /^cloz-crew \(main\) +↑12k ↓800 · 31k\/1\.0M \(3\.1%\) · 5h 3% · claude-x$/);
	for (const w of [1, 5, 20, 30]) assert.ok(visibleWidth(headerLine(w, parts, id)) <= w);
});

test("header line: unknown context, long cwd, width 20", () => {
	const unknown = headerLine(70, { cwd: "c", branch: null, model: "m", statuses: [], context: "?/200k" }, id);
	assert.match(unknown, /^c +\?\/200k · m$/);
	const long = { cwd: "x".repeat(80), branch: "main", model: "claude-x", statuses: ["5h 3%"], totals: "↑1k", context: "1k/1.0M (0.1%)" };
	assert.equal(visibleWidth(headerLine(40, long, id)), 40);
	assert.doesNotThrow(() => headerLine(20, long, id));
	assert.ok(visibleWidth(headerLine(20, long, id)) <= 20);
});

const pfg = (_r: string, t: string) => t;
const NOW = 1_700_000_000_000;
test("usage panel: normal, limit reached, empty; exact width", () => {
	const r = { at: NOW - 5 * 60000, windows: [{ label: "5 hours", percent: 42, resetAt: NOW + 90 * 60000 }, { label: "7 days", percent: 100, resetAt: NOW + 3 * 86400000 }] };
	const normal = usagePanel(r, 64, NOW, pfg);
	assert.ok(normal.every((l) => visibleWidth(l) === 64));
	assert.match(normal.join("\n"), /5 hours +█{8}░{12}  42%  resets in 1h 30m/);
	assert.match(normal.join("\n"), /7 days +█{20} 100%  resets in 3d 0h/);
	assert.match(normal.join("\n"), /updated 5m ago/);
	assert.doesNotMatch(normal.join("\n"), /LIMIT REACHED/);
	assert.match(usagePanel({ ...r, status: "rejected" }, 64, NOW, pfg).join("\n"), /LIMIT REACHED · updated 5m ago/);
	const empty = usagePanel(undefined, 70, NOW, pfg);
	assert.match(empty.join("\n"), /No usage yet/);
	assert.ok(empty.every((l) => visibleWidth(l) === 70));
	for (const w of [1, 8, 20]) assert.doesNotThrow(() => usagePanel(r, w, NOW, pfg));
});

test("usage panel closes on esc, enter, q only", () => {
	let closed = 0;
	const p = new UsagePanel(() => undefined, pfg, () => closed++, () => NOW);
	for (const k of ["\x1b", "\r", "q", "x"]) p.handleInput(k);
	assert.equal(closed, 3);
});
