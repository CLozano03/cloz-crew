import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { visibleWidth } from "@earendil-works/pi-tui";
import { loadThemeFromPath } from "../node_modules/@earendil-works/pi-coding-agent/dist/modes/interactive/theme/theme.js";
import { BAND, bandOf, promptBand } from "../lib/band.ts";
import { renderCard } from "../lib/report-card.ts";

const NAMES = ["tokyo-night", "catppuccin", "kanagawa", "rose-pine"];
const path = (n: string) => new URL(`../themes/${n}.json`, import.meta.url).pathname;
const json = (n: string) => JSON.parse(readFileSync(path(n), "utf8"));
const hex = (t: any, v: string): string => (v.startsWith("#") ? v : hex(t, t.vars[v]));
const lum = (h: string) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16) / 255)
	.map((c) => (c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4))
	.reduce((sum, c, i) => sum + c * [0.2126, 0.7152, 0.0722][i]!, 0);
const contrast = (a: string, b: string) => (Math.max(lum(a), lum(b)) + 0.05) / (Math.min(lum(a), lum(b)) + 0.05);

test("the package ships the themes, and pi loads each one", () => {
	assert.deepEqual(JSON.parse(readFileSync(new URL("../package.json", import.meta.url), "utf8")).pi.themes, ["./themes"]);
	for (const n of NAMES) assert.equal(loadThemeFromPath(path(n), "truecolor").name, n);
});

test("band: visible but soft on the background, text at 4.5:1 or more", () => {
	for (const n of NAMES) {
		const t = json(n);
		const bg = hex(t, t.export.pageBg), band = hex(t, t.colors.searchMatchBg), text = hex(t, t.colors.userMessageText);
		assert.ok(contrast(band, bg) >= 1.5 && contrast(band, bg) <= 3, `${n} band ${contrast(band, bg)}`);
		assert.ok(contrast(text, band) >= 4.5, `${n} text ${contrast(text, band)}`);
	}
	const t = json("tokyo-night");
	assert.deepEqual([hex(t, t.colors.searchMatchBg), hex(t, t.export.pageBg)], ["#414868", "#1a1b26"]);
});

test("selection bar: text in every colour stays readable on selectedBg", () => {
	for (const n of NAMES) {
		const t = json(n);
		const on = (k: string) => contrast(hex(t, t.colors[k]), hex(t, t.colors.selectedBg));
		for (const k of ["muted", "accent", "error", "warning", "success"]) assert.ok(on(k) >= 4.4, `${n} ${k} ${on(k)}`);
		assert.ok(on("dim") >= 2.8, `${n} dim ${on("dim")}`);
	}
});

test("band and cards use the active theme; only system falls back to fixed colours", () => {
	const theme = loadThemeFromPath(path("tokyo-night"), "truecolor");
	const line = promptBand("hola", 12, theme);
	assert.ok(line.startsWith("\x1b[48;2;65;72;104m\x1b[38;2;192;202;245m"));
	assert.equal(visibleWidth(line), 12);
	const head = renderCard("cloz-report", "01-a: x\nSTATUS: DONE", false, 40, theme)[0]!;
	assert.ok(head.includes("\x1b[38;2;158;206;106m\x1b[7;1m"), JSON.stringify(head));
	assert.doesNotMatch(head, /[34]8;5;/);
	assert.equal(visibleWidth(head), 40);
	assert.equal(bandOf({ ...theme, name: "system" } as any), BAND);
	assert.match(renderCard("cloz-report", "01-a: x\nSTATUS: DONE", false, 40, { name: "system" } as any)[0]!, /48;5;28/);
});
