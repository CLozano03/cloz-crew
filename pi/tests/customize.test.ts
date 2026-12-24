import assert from "node:assert/strict";
import { existsSync, lstatSync, mkdtempSync, readdirSync, readFileSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { visibleWidth } from "@earendil-works/pi-tui";
import { loadThemeFromPath } from "../node_modules/@earendil-works/pi-coding-agent/dist/modes/interactive/theme/theme.js";
import { loadPrefs, prefs, setPref } from "../lib/prefs.ts";
import customize from "../extensions/customize.ts";
import { CustomizePanel, setHerdrTheme } from "../lib/customize.ts";

const tmp = () => mkdtempSync(join(tmpdir(), "cloz-customize-"));
const file = (text: string, name = "config.toml") => { const p = join(tmp(), name); writeFileSync(p, text); return p; };
const ok = async () => true;
const CONFIG = `# [theme]
[ui]
name = "keep-ui"

[theme] # colours
# name = "catppuccin"
auto_switch = false
  name  =  "tokyo-night"   # mine, ñ
[terminal]
name = "keep-terminal"
`;

test("herdr: only the value of name in [theme] changes, atomically", async () => {
	for (const text of [CONFIG, CONFIG.replaceAll("\n", "\r\n")]) {
		const p = file(text);
		let reloads = 0;
		assert.equal(await setHerdrTheme("kanagawa", p, async () => !!++reloads), undefined);
		assert.equal(readFileSync(p, "utf8"), text.replace('"tokyo-night"', '"kanagawa"'));
		assert.equal(reloads, 1);
		assert.deepEqual(readdirSync(join(p, "..")), ["config.toml"]);
	}
});

test("herdr: a symlinked config stays a symlink", async () => {
	const target = file(CONFIG, "real.toml");
	const link = join(tmp(), "config.toml");
	symlinkSync(target, link);
	await setHerdrTheme("rose-pine", link, ok);
	assert.ok(lstatSync(link).isSymbolicLink());
	assert.equal(readFileSync(target, "utf8"), CONFIG.replace('"tokyo-night"', '"rose-pine"'));
});

test("herdr: no config, no [theme] or no name: nothing written, no reload, a notice", async () => {
	const never = async () => assert.fail("reloaded");
	const missing = join(tmp(), "config.toml");
	assert.match((await setHerdrTheme("kanagawa", missing, never))!, /herdr/);
	assert.throws(() => readFileSync(missing));
	for (const text of ['[ui]\nname = "a"\n', '[theme]\n# name = "catppuccin"\n[ui]\nname = "a"\n']) {
		const p = file(text);
		assert.match((await setHerdrTheme("kanagawa", p, never))!, /herdr/);
		assert.equal(readFileSync(p, "utf8"), text);
	}
});

test("herdr: a failed reload puts the old name back", async () => {
	const p = file(CONFIG);
	assert.match((await setHerdrTheme("kanagawa", p, async () => false))!, /herdr/);
	assert.equal(readFileSync(p, "utf8"), CONFIG);
});

const theme = (n: string) => loadThemeFromPath(new URL(`../themes/${n}.json`, import.meta.url).pathname, "truecolor");

const MODELS = [{ provider: "a", id: "opus" }, { provider: "a", id: "sonnet" }];

/** Runs /customize against temporary settings and herdr paths, feeding `keys` to the panel. */
async function run(keys: string[], settings: string, editor = true) {
	const dir = tmp();
	writeFileSync(join(dir, "settings.json"), settings);
	process.env.PI_CODING_AGENT_DIR = dir;
	process.env.HERDR_CONFIG_PATH = join(dir, "no-herdr.toml"); // never the real one, so never a real reload
	const set: unknown[] = [], notices: string[] = [], frames: string[][] = [];
	(globalThis as any)[Symbol.for("@earendil-works/pi-coding-agent:theme")] = theme("tokyo-night");
	process.env.CLOZ_PI_PREFS = join(dir, "cloz", "pi.json");
	let handler: any;
	const sent: string[] = [];
	customize({
		registerCommand: (_n: string, c: any) => (handler = c.handler),
		getThinkingLevel: () => "low",
		setModel: async (m: any) => (sent.push(`model ${m.id}`), true),
		getCommands: () => [{ name: "corte", source: "extension" }, { name: "voice-settings", source: "extension" }, { name: "customize", source: "extension" }, { name: "skill:x", source: "skill" }],
		events: { emit: (_n: string, e: any) => { if (editor) { e.sent = true; sent.push(e.text); } } },
	} as any);
	const ui = {
		theme: theme("tokyo-night"),
		getTheme: theme,
		setTheme: (t: any) => (set.push(typeof t === "string" ? t : { preview: t.name }), { success: true }),
		notify: (m: string) => notices.push(m),
		setEditorText: (t: string) => sent.push(`typed ${t}`),
		custom: (factory: any) => new Promise((done) => {
			const panel = factory({ requestRender() {} }, ui.theme, { matches: (d: string, k: string) => d === ({ "tui.select.confirm": ENTER, "tui.select.cancel": ESC } as any)[k] }, done);
			frames.push(panel.render(60));
			void (async () => { for (const k of keys) { panel.handleInput(k); await new Promise((r) => setTimeout(r, 1)); frames.push(panel.render(60)); } })();
		}),
	};
	await handler("", { mode: "tui", ui, sessionManager: { getBranch: () => [] }, model: MODELS[0], scopedModels: [], modelRegistry: { getAvailable: () => MODELS } });
	await new Promise((r) => setTimeout(r, 5));
	const pref = existsSync(process.env.CLOZ_PI_PREFS) ? JSON.parse(readFileSync(process.env.CLOZ_PI_PREFS, "utf8")) : undefined;
	return { sent, pref, set, notices, frames, saved: readFileSync(join(dir, "settings.json"), "utf8"), files: readdirSync(dir) };
}
const SETTINGS = '{"theme":"tokyo-night","other":{"a":1}}';
const DOWN = "\x1b[B", UP = "\x1b[A", ENTER = "\r", ESC = "\x1b";

const plain = (lines: string[]) => lines.join("\n").replace(/\x1b\[[0-9;]*m/g, "");
const TAB = "\t", RIGHT = "\x1b[C", LEFT = "\x1b[D";

test("/customize: changing the palette previews, Esc restores and writes nothing", async () => {
	const r = await run([RIGHT, "l", "h", LEFT, "l", ESC], SETTINGS);
	assert.deepEqual(r.set, [...["catppuccin", "kanagawa", "catppuccin", "tokyo-night", "catppuccin"].map((n) => ({ preview: n })), "tokyo-night"]);
	assert.equal(r.saved, SETTINGS);
	assert.deepEqual(r.files, ["settings.json"]);
	const text = plain(r.frames[1]!);
	for (const s of ["Customize", "› Aspecto", "Modelo", "Workers", "Voz", "Pi…", "‹ Catppuccin ›", "● Sí", "DONE · 01-ticket"]) assert.ok(text.includes(s), s);
	for (const line of r.frames[1]!) assert.equal(visibleWidth(line), 60);
});

test("/customize: Esc restores the instance, not the name, when the saved theme differs (writes nothing)", async () => {
	const r = await run(["l", ESC], "{}");
	assert.deepEqual(r.set, [{ preview: "catppuccin" }, { preview: "tokyo-night" }]);
	assert.equal(r.saved, "{}");
});

test("/customize: Enter saves theme and terminalTheme, keeps other keys, says herdr did not change; Esc then keeps it", async () => {
	const r = await run(["l", ENTER, ESC], SETTINGS);
	assert.deepEqual(JSON.parse(r.saved), { theme: "catppuccin", other: { a: 1 }, terminalTheme: false });
	assert.equal(r.set.at(-1), "catppuccin");
	assert.match(r.notices.join(), /herdr/);
});

test("/customize: unreadable settings are not overwritten", async () => {
	const r = await run(["l", ENTER, ESC], "{ broken");
	assert.equal(r.saved, "{ broken");
	assert.match(r.notices.join(), /settings/);
	assert.deepEqual(r.set.at(-1), { preview: "catppuccin" });
});

test("/customize: a switch applies and is saved at once; the theme is not touched", async () => {
	const r = await run([DOWN, "l", ESC], SETTINGS);
	assert.deepEqual(r.pref, { barCost: false });
	assert.equal(prefs.barCost, false);
	assert.deepEqual(r.set, []);
	loadPrefs({});
	assert.equal(prefs.barCost, false, "read back from the file");
});

test("prefs: the environment beats the file; wrong types and broken files give defaults", () => {
	const file = process.env.CLOZ_PI_PREFS = join(tmp(), "pi.json");
	writeFileSync(file, '{"toolMaxLines":400,"toolMaxBytes":-1,"vim":"no","modelSwitch":true}');
	loadPrefs({ CLOZ_MODEL_SWITCH: "0" });
	assert.deepEqual([prefs.toolMaxLines, prefs.toolMaxBytes, prefs.vim, prefs.modelSwitch], [400, 20000, true, false]);
	loadPrefs({ CLOZ_TOOL_MAX_LINES: "50" });
	assert.equal(prefs.toolMaxLines, 50);
	writeFileSync(file, "{ broken");
	loadPrefs({});
	assert.equal(prefs.toolMaxLines, 200);
	assert.throws(() => setPref("vim", false));
	assert.equal(readFileSync(file, "utf8"), "{ broken");
});

test("/customize: rows open pi's menus, or type the command when no editor takes it; plain commands are not listed", async () => {
	assert.deepEqual((await run([TAB, DOWN, DOWN, DOWN, ENTER], SETTINGS)).sent, ["/scoped-models"]);
	assert.deepEqual((await run(["\x1b[Z", ENTER], SETTINGS)).sent, ["/settings"]);
	assert.deepEqual((await run(["\x1b[Z", ENTER], SETTINGS, false)).sent, ["typed /settings"]);
	const CTRL_N = "\x0e", CTRL_P = "\x10";
	const r = await run([CTRL_N, CTRL_N, CTRL_P, CTRL_P, CTRL_P, ESC], SETTINGS);
	for (const [i, category] of ["Aspecto", "Modelo", "Workers", "Modelo", "Aspecto", "Pi…"].entries()) assert.ok(plain(r.frames[i]!).includes(`│ › ${category}`), category);
	assert.ok(!r.frames.some((f) => plain(f).includes("/corte")));
});

test("prefs and the usage reading are shared between the copies pi gives each extension", async () => {
	for (const [file, name] of [["prefs", "prefs"], ["usage-state", "usageState"]]) {
		const [a, b] = await Promise.all([1, 2].map((n) => import(`../lib/${file}.ts?copy=${n}`)));
		assert.notEqual(a, b);
		assert.equal(a[name!], b[name!]);
	}
});

test("/customize: model and profiles are picked inside the panel; Esc goes back a level", async () => {
	const m = await run([TAB, ENTER, "/", "s", "o", "n", ENTER, ESC], SETTINGS);
	assert.deepEqual(m.sent, ["model sonnet"]);
	assert.match(plain(m.frames[2]!), /Customize[^]*Modelo de esta sesión[^]*→ a\/opus/);
	assert.match(plain(m.frames[7]!), /› Modelo/);
	const p = await run([TAB, TAB, ENTER, ENTER, ESC, ESC, ESC], SETTINGS);
	assert.match(plain(p.frames[2]!), /docs +claude-sonnet-5-6[^]*explore[^]*› Workers/);
	assert.match(plain(p.frames[3]!), /Edit docs[^]*→ DESCRIPTION/);
	assert.match(plain(p.frames[4]!), /DESCRIPTION: Short description[^]*rites or updates/);
	assert.match(plain(p.frames[5]!), /Edit docs/);
	assert.match(plain(p.frames[6]!), /› Workers/);
	for (const f of p.frames) for (const line of f) assert.equal(visibleWidth(line), 60);
});

test("panel text field: starts with the value, Enter gives the edited text, Esc gives nothing", async () => {
	const panel = new CustomizePanel(() => [], () => undefined, () => {});
	const ui = panel.dialogs({ theme: theme("tokyo-night"), notify() {} } as any, { requestRender() {} }, {});
	const edited = ui.input("DESCRIPTION", "", { value: "docs" });
	for (const k of [" ", "X", ENTER]) panel.handleInput(k);
	assert.equal(await edited, "docs X");
	const left = ui.input("DESCRIPTION", "docs");
	panel.handleInput(ESC);
	assert.equal(await left, undefined);
});

test("panel lends its window: what a command opens is drawn inside, stacked, and ui is given back", async () => {
	const panel = new CustomizePanel(() => [], () => undefined, () => {});
	const original = () => assert.fail("opened outside");
	const ui: any = { theme: theme("tokyo-night"), notify() {}, custom: original, select: original, input: original, confirm: original };
	const keys = { matches: () => false }, abort = new AbortController();
	const got: unknown[] = [];
	const giveBack = panel.lend(ui, { requestRender() {} }, keys);
	const first = ui.custom(async (_t: any, _th: any, _k: any, done: any) => ({ render: () => ["FIRST"], handleInput: done }));
	await Promise.resolve();
	const second = ui.select("SECOND", ["a"], { signal: abort.signal });
	assert.match(plain(panel.render(60)), /SECOND/);
	abort.abort();
	got.push(await second);
	assert.match(plain(panel.render(60)), /FIRST/);
	panel.handleInput("x");
	got.push(await first);
	giveBack();
	assert.deepEqual(got, [undefined, "x"]);
	assert.equal(ui.custom, original);
	assert.equal(ui.select, original);
});
