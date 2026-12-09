import assert from "node:assert/strict";
import test from "node:test";
import { Container, type Component } from "@earendil-works/pi-tui";
import { renderLayoutFrame } from "../node_modules/@earendil-works/pi-tui/dist/layout.js";
import { canPin, headerLines, installedTuiVersion, installPinnedHeader, isAuditedPiTuiVersion, rootMouseY, rootRows } from "../lib/pinned-header.ts";

const V = "1.8.0";
const lines = (...l: string[]): Component => ({ invalidate() {}, render: () => l });
function fakeTui(mode = "fullscreen", root: unknown = lines("t1", "t2", "t3", "t4")) {
	const calls: unknown[] = [];
	const tui = { mode, layoutRoot: root, setLayoutRoot(r: unknown) { calls.push(r); this.layoutRoot = r; } };
	return { tui, calls };
}
const frame = (tui: { layoutRoot: unknown }, h: number) => renderLayoutFrame(tui.layoutRoot as Component, 10, h, () => {}).lines;

test("layout math", () => {
	assert.equal(rootRows(24), 23);
	assert.equal(rootRows(0), 0);
	assert.equal(rootMouseY(5), 4);
	assert.deepEqual(headerLines(() => "a\nb", 10), ["a"]);
	assert.deepEqual(headerLines(() => "", 10), [""]);
});

test("audited versions", () => {
	assert.ok(isAuditedPiTuiVersion("1.8.0"));
	assert.ok(!isAuditedPiTuiVersion("9.9.9"));
	assert.ok(!isAuditedPiTuiVersion(undefined));
});

test("fallback: regular mode, unaudited version, missing internals patch nothing", () => {
	const a = fakeTui("regular");
	assert.equal(installPinnedHeader(a.tui, () => "H", { version: V }).pinned, false);
	const b = fakeTui();
	assert.equal(installPinnedHeader(b.tui, () => "H", { version: "0.0.1" }).pinned, false);
	const c = fakeTui("fullscreen", null);
	assert.equal(installPinnedHeader(c.tui, () => "H", { version: V }).pinned, false);
	const d = { mode: "fullscreen", layoutRoot: lines("x") };
	assert.equal(installPinnedHeader(d, () => "H", { version: V }).pinned, false);
	assert.equal(installPinnedHeader(null as never, () => "H", { version: V }).pinned, false);
	assert.deepEqual([a.calls, b.calls, c.calls], [[], [], []]);
	assert.equal(canPin(d, V), false);
});

test("pins row 0, transcript shrinks by one, first and last rows", () => {
	const { tui } = fakeTui();
	const h = installPinnedHeader(tui, () => "HEADER", { version: V });
	assert.equal(h.pinned, true);
	const f = frame(tui, 6);
	assert.equal(f.length, 6);
	assert.equal(f[0].trim(), "HEADER");
	assert.deepEqual(f.slice(1, 5).map((l) => l.trim()), ["t1", "t2", "t3", "t4"]);
	console.log([...f.slice(0, 3), "...", ...f.slice(-3)].map((l) => `|${l}|`).join("\n"));
	// tall transcript: still 1 header row + clipped viewport
	const tall = fakeTui("fullscreen", lines(...Array.from({ length: 50 }, (_, i) => `r${i}`)));
	installPinnedHeader(tall.tui, () => "HEADER", { version: V });
	const g = frame(tall.tui, 6);
	assert.equal(g.length, 6);
	assert.ok(g[0].startsWith("HEADER"));
});

test("idempotent install, row swap, teardown restores original", () => {
	const root = lines("a");
	const { tui, calls } = fakeTui("fullscreen", root);
	const h1 = installPinnedHeader(tui, () => "ONE", { version: V });
	const h2 = installPinnedHeader(tui, () => "TWO", { version: V });
	assert.equal(h1, h2);
	assert.equal(calls.length, 1);
	assert.ok(frame(tui, 3)[0].startsWith("TWO"));
	h1.uninstall();
	h1.uninstall();
	assert.equal(tui.layoutRoot, root);
	assert.equal(calls.length, 2);
	// reinstall after teardown works and does not nest
	installPinnedHeader(tui, () => "THREE", { version: V });
	assert.equal(calls.length, 3);
});

test("teardown when someone else replaced the root only hides the header", () => {
	const { tui } = fakeTui();
	const h = installPinnedHeader(tui, () => "H", { version: V });
	const stack = tui.layoutRoot as Component;
	tui.layoutRoot = new Container();
	h.uninstall();
	assert.ok(!stack.render(10).some((l) => l.includes("H")));
});

// Regression: in a live pi the version used to resolve to undefined (createRequire from the extension file could not
// find pi-tui), so canPin() was always false and the header silently kept scrolling.
test("installed pi-tui version is detected and audited", () => {
	assert.equal(typeof installedTuiVersion, "string");
	assert.ok(isAuditedPiTuiVersion(installedTuiVersion), `unaudited pi-tui ${String(installedTuiVersion)}`);
});
