import assert from "node:assert/strict";
import test from "node:test";
import { CURSOR_MARKER, visibleWidth } from "@earendil-works/pi-tui";
import { framePrompt, PROMPT_INDENT, type Fg } from "../lib/prompt-chrome.ts";
import { usagePanel, UsagePanel } from "../lib/usage-panel.ts";
import { headerRow, formatTokens, tokensLabel, usagePercent, type HeaderData } from "../lib/header-row.ts";
import { countDirty, shortPath } from "../extensions/footer.ts";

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

test("usage panel: r refreshes (when wired), shows hints and refresh state", () => {
	let n = 0, st: "idle" | "refreshing" | "failed" = "idle";
	const r = { at: NOW - 60000, windows: [{ label: "5 hours", percent: 10 }] };
	const p = new UsagePanel(() => r, pfg, () => {}, () => NOW, { refresh: () => n++, state: () => st });
	p.handleInput("r"); p.handleInput("R");
	assert.equal(n, 1);
	assert.doesNotThrow(() => new UsagePanel(() => r, pfg, () => {}, () => NOW).handleInput("r"));
	assert.match(p.render(64).join("\n"), /r refresh · esc close/);
	assert.doesNotMatch(p.render(64).join("\n"), /refreshing|failed/);
	st = "refreshing"; assert.match(p.render(64).join("\n"), /updated 1m ago · refreshing…/);
	st = "failed"; assert.match(p.render(64).join("\n"), /refresh failed, showing last reading/);
	assert.match(usagePanel(undefined, 90, NOW, pfg).join("\n"), /press r to fetch/);
	assert.match(usagePanel(undefined, 90, NOW, pfg, "refreshing").join("\n"), /Fetching usage/);
});

const hd = (o: Partial<HeaderData> = {}): HeaderData => ({ cwd: "~/work/cloz-crew", branch: "main", dirty: 3, model: "claude-x", thinking: "high", ctxPercent: 6, cost: 0.1234, tokens: "↑12k ↓800", usage: 42, ...o });
const CODE: Record<string, number> = { accent: 36, warning: 33, error: 31, dim: 2, muted: 90, border: 34 };
const strip = (s: string) => s.replace(/\x1b\[[0-9;]*m/g, ""); // eslint-disable-line no-control-regex
const tag = (r: string, t: string) => `\x1b[${CODE[r]}m${t}\x1b[0m`;

test("header row: full layout at 160", () => {
	const l = headerRow(160, hd(), fg);
	assert.equal(visibleWidth(l), 160);
	assert.match(l, /^ ~\/work\/cloz-crew main ±3 ◆ claude-x · high +↑12k ↓800 ◆ ctx ─{8} 6% ◆ \$0\.123 ◆ usage ━{3}─{5} 42% · alt\+u $/);
});

test("header row degrades in order and never exceeds width", () => {
	assert.doesNotMatch(headerRow(100, hd(), fg), /alt\+u|↑12k/);
	assert.match(headerRow(100, hd(), fg), /ctx ─{8} 6%/);
	const w60 = headerRow(60, hd(), fg);
	assert.ok(!w60.includes("─".repeat(8)) && /ctx/.test(w60));
	assert.ok(headerRow(160, hd(), fg).startsWith(" ") && headerRow(160, hd(), fg).endsWith(" "), "1-column margin");
	for (let w = 1; w <= 170; w++) assert.ok(visibleWidth(headerRow(w, hd(), fg)) <= w, `width ${w}`);
	assert.doesNotThrow(() => headerRow(20, hd({ cwd: "/x".repeat(40) }), fg));
});

test("header row: unknown context, no git, no dirty, no usage", () => {
	const l = headerRow(160, hd({ ctxPercent: null, branch: null, dirty: 0, usage: null, thinking: undefined }), fg);
	assert.match(l, /ctx ─{8} \?/);
	assert.doesNotMatch(l, /±|usage|main|high/);
	assert.match(headerRow(160, hd({ dirty: 0 }), fg), /main ◆/);
});

test("header row roles: escalation and limit reached", () => {
	const r = (o: Partial<HeaderData>) => headerRow(160, hd(o), tag);
	assert.match(r({ ctxPercent: 50 }), /\x1b\[36m━+/);
	assert.match(r({ ctxPercent: 80 }), /\x1b\[33m━+\x1b\[0m\x1b\[2m─*\x1b\[0m \x1b\[33m80%/);
	assert.match(r({ ctxPercent: 95 }), /\x1b\[31m━+/);
	assert.match(r({ dirty: 3 }), /\x1b\[33m±3/);
	assert.equal(usagePercent({ at: 0, status: "rejected", windows: [{ label: "5 hours", percent: 80 }] }), 100);
	assert.match(r({ usage: usagePercent({ at: 0, status: "rejected", windows: [{ label: "5 hours", percent: 80 }] }) }), /\x1b\[31m100%/);
	assert.equal(usagePercent({ at: 0, windows: [{ label: "5 hours", percent: 42 }, { label: "7 days", percent: 9 }] }), 42);
	assert.equal(usagePercent(undefined), null);
});

test("tokensLabel omits zeros; shortPath uses ~; countDirty is 0 outside git", async () => {
	assert.equal(tokensLabel({ input: 12000, output: 800, cost: 1 }), "↑12k ↓800");
	assert.equal(tokensLabel({ input: 0, output: 0, cost: 0 }), "");
	assert.equal(shortPath("/home/u/work", "/home/u"), "~/work");
	assert.equal(shortPath("/etc", "/home/u"), "/etc");
	assert.equal(await countDirty("/"), 0);
	assert.ok((await countDirty(process.cwd())) >= 0);
	assert.equal(strip(tag("dim", "a")), "a");
});
