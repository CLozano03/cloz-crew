import { UserMessageComponent } from "@earendil-works/pi-coding-agent";
import promptBandExtension from "../extensions/prompt-band.ts";
import { test } from "node:test";
import assert from "node:assert/strict";
import { visibleWidth } from "@earendil-works/pi-tui";
import { BAND, paint, promptBand } from "../lib/band.ts";
import { framePrompt } from "../lib/prompt-chrome.ts";

test("full width, and the band survives resets inside the line", () => {
	const l = paint("a\x1b[7mb\x1b[0mc", 10);
	assert.equal(visibleWidth(l), 10);
	assert.ok(l.startsWith(BAND));
	assert.ok(l.includes(`\x1b[0m${BAND}c`));
	assert.ok(l.endsWith("\x1b[0m"));
});
test("a sent prompt replaces the theme's colours, so it reads on any terminal", () => {
	const l = promptBand("\x1b[48;2;32;53;64m \x1b[38;5;244m❯\x1b[39m hola\x1b[49m", 12);
	assert.doesNotMatch(l, /48;2|38;5;244|\x1b\[49m/);
	assert.equal(visibleWidth(l), 12);
});
test("editor: the line being typed has no band, the arrow is accented", () => {
	const out = framePrompt(["──", "one", "two", "──", "menu"], 20, { border: (s) => s, fg: (r, t) => `<${r}>${t}`, autocompleteHeight: 1 });
	assert.ok(out.every((l) => !l.includes(BAND)));
	assert.ok(out[1]!.startsWith("<accent>› one"));
});

test("a sent prompt still renders once its session's ctx is stale (/reload, /new)", () => {
	const proto = UserMessageComponent.prototype as any;
	proto.render = () => ["hola"];
	let stale = false;
	const ui = { theme: undefined };
	const ctx = {
		get ui() {
			if (stale) throw new Error("extension ctx is stale");
			return ui;
		},
	};
	promptBandExtension({ on: (_e: string, handler: Function) => handler({}, ctx) } as any);
	stale = true;
	assert.match(proto.render(10)[0], /hola/);
});
