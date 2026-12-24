import assert from "node:assert/strict";
import { lstatSync, mkdtempSync, readdirSync, readFileSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { visibleWidth } from "@earendil-works/pi-tui";
import { loadThemeFromPath } from "../node_modules/@earendil-works/pi-coding-agent/dist/modes/interactive/theme/theme.js";
import customize from "../extensions/customize.ts";
import { setHerdrTheme } from "../lib/customize.ts";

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

/** Runs /customize against temporary settings and herdr paths, feeding `keys` to the panel. */
async function run(keys: string[], settings: string) {
	const dir = tmp();
	writeFileSync(join(dir, "settings.json"), settings);
	process.env.PI_CODING_AGENT_DIR = dir;
	process.env.HERDR_CONFIG_PATH = join(dir, "no-herdr.toml"); // never the real one, so never a real reload
	const set: unknown[] = [], notices: string[] = [], frames: string[][] = [];
	(globalThis as any)[Symbol.for("@earendil-works/pi-coding-agent:theme")] = theme("tokyo-night");
	let handler: any;
	customize({ registerCommand: (_n: string, c: any) => (handler = c.handler) } as any);
	const ui = {
		theme: theme("tokyo-night"),
		getTheme: theme,
		setTheme: (t: any) => (set.push(typeof t === "string" ? t : { preview: t.name }), { success: true }),
		notify: (m: string) => notices.push(m),
		custom: (factory: any) => new Promise((done) => {
			const panel = factory({ requestRender() {} }, ui.theme, {}, done);
			frames.push(panel.render(60));
			for (const k of keys) { panel.handleInput(k); frames.push(panel.render(60)); }
		}),
	};
	await handler("", { mode: "tui", ui });
	return { set, notices, frames, saved: readFileSync(join(dir, "settings.json"), "utf8"), files: readdirSync(dir) };
}
const SETTINGS = '{"theme":"tokyo-night","other":{"a":1}}';
const DOWN = "\x1b[B", UP = "\x1b[A", ENTER = "\r", ESC = "\x1b";

test("/customize: moving previews, Esc restores and writes nothing", async () => {
	const r = await run([DOWN, "j", "k", UP, "j", ESC], SETTINGS);
	assert.deepEqual(r.set, [...["catppuccin", "kanagawa", "catppuccin", "tokyo-night", "catppuccin"].map((n) => ({ preview: n })), "tokyo-night"]);
	assert.equal(r.saved, SETTINGS);
	assert.deepEqual(r.files, ["settings.json"]);
	const text = r.frames[1]!.join("\n").replace(/\x1b\[[0-9;]*m/g, "");
	for (const s of ["Customize", "● Tokyo Night", "› Catppuccin", "Rosé Pine", "Vista previa", "DONE · 01-ticket", "Enter aplica · Esc cancela"]) assert.ok(text.includes(s), s);
	for (const line of r.frames[1]!) assert.equal(visibleWidth(line), 60);
});

test("/customize: Esc restores the instance, not the name, when the saved theme differs (writes nothing)", async () => {
	const r = await run(["j", ESC], "{}");
	assert.deepEqual(r.set, [{ preview: "catppuccin" }, { preview: "tokyo-night" }]);
	assert.equal(r.saved, "{}");
});

test("/customize: Enter saves theme and terminalTheme, keeps other keys, says herdr did not change", async () => {
	const r = await run(["j", ENTER], SETTINGS);
	assert.deepEqual(JSON.parse(r.saved), { theme: "catppuccin", other: { a: 1 }, terminalTheme: false });
	assert.equal(r.set.at(-1), "catppuccin");
	assert.match(r.notices.join(), /herdr/);
});

test("/customize: unreadable settings are not overwritten", async () => {
	const r = await run(["j", ENTER], "{ broken");
	assert.equal(r.saved, "{ broken");
	assert.match(r.notices.join(), /settings/);
});
