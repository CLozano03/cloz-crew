import { readFileSync, realpathSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { VERSION as PI_VERSION } from "@earendil-works/pi-coding-agent";
import { VStack, type Component } from "@earendil-works/pi-tui";

// Pins one row at the top of the fullscreen frame. pi-tui's fullscreen TuiAltScreen paints a layout tree
// (layoutRoot) over the whole terminal and routes mouse events by layout boxes, so wrapping the existing root in a
// VStack [header(1 row), root(fills)] shrinks the transcript viewport by one row and keeps mouse coordinates right
// with no manual offset. Internals touched (pi-tui 1.8, dist/tui-alt-screen.js):
//   TuiAltScreen.mode (public), TuiAltScreen.setLayoutRoot() (public, ViewportTUI),
//   TuiAltScreen.layoutRoot (PRIVATE field, read-only here; there is no public getter).
// Anything missing or an unaudited version => nothing is patched and the caller keeps ctx.ui.setHeader.

export const AUDITED_PI_TUI_VERSIONS = Object.freeze(["1.8.0", "1.9.0"] as const);

export function isAuditedPiTuiVersion(version: unknown): boolean {
	return typeof version === "string" && (AUDITED_PI_TUI_VERSIONS as readonly string[]).includes(version);
}

/**
 * Version of the pi-tui the host actually runs. `createRequire(import.meta.url)("@earendil-works/pi-tui/package.json")`
 * does NOT resolve from an extension file in a live pi (no node_modules next to it), which left the version undefined
 * and made the pin silently fall back. Locate the package from the resolved entry point instead (as the Vim adapter
 * does); pi-coding-agent's VERSION (released in lockstep with pi-tui) is the last resort.
 */
function resolveTuiVersion(): unknown {
	try {
		let dir = dirname(realpathSync(fileURLToPath(import.meta.resolve("@earendil-works/pi-tui"))));
		for (let i = 0; i < 6; i++, dir = dirname(dir)) {
			try {
				const meta = JSON.parse(readFileSync(join(dir, "package.json"), "utf8")) as { name?: string; version?: unknown };
				if (meta.name === "@earendil-works/pi-tui") return meta.version;
			} catch { /* keep walking up */ }
		}
	} catch { /* import.meta.resolve unavailable */ }
	try { return (createRequire(import.meta.url)("@earendil-works/pi-tui/package.json") as { version?: unknown }).version; } catch { /* not resolvable here */ }
	return PI_VERSION;
}
export const installedTuiVersion: unknown = resolveTuiVersion();

type HostTui = { mode?: unknown; layoutRoot?: unknown; setLayoutRoot?: unknown };
type Root = Component | undefined;

export interface PinnedHeader { readonly pinned: boolean; uninstall(): void }
export interface PinnedHeaderOptions { version?: unknown }

const NOT_PINNED: PinnedHeader = { pinned: false, uninstall() {} };
const installs = new WeakMap<object, PinnedHeader & { setRow(row: (width: number) => string): void }>();

/** Rows the header reserves from the viewport: always exactly one. */
export const HEADER_ROWS = 1;

/** Exactly one line for `width`: first line only, empty string if the renderer returns nothing. */
export function headerLines(row: (width: number) => string, width: number): string[] {
	return [row(Math.max(1, width)).split("\n", 1)[0] ?? ""];
}

/** Layout math: rows left for the transcript root, and the screen->root mouse row. */
export function rootRows(screenRows: number): number { return Math.max(0, screenRows - HEADER_ROWS); }
export function rootMouseY(screenY: number): number { return screenY - HEADER_ROWS; }

/** True when the host exposes everything the technique needs. */
export function canPin(tui: HostTui, version: unknown = installedTuiVersion): boolean {
	if (!isAuditedPiTuiVersion(version)) return false;
	if (tui.mode !== "fullscreen" || typeof tui.setLayoutRoot !== "function") return false;
	const root = tui.layoutRoot as { render?: unknown } | undefined;
	return typeof root === "object" && root !== null && typeof root.render === "function";
}

/** Install (idempotent per tui; a second call only swaps the row renderer). Never throws; unpinned => caller falls back. */
export function installPinnedHeader(tui: HostTui, row: (width: number) => string, options: PinnedHeaderOptions = {}): PinnedHeader {
	try {
		const existing = installs.get(tui);
		if (existing) { existing.setRow(row); return existing; }
		const version = "version" in options ? options.version : installedTuiVersion;
		if (!canPin(tui, version)) return NOT_PINNED;
		const original = tui.layoutRoot as Component;
		const set = (root: Root) => (tui.setLayoutRoot as (r: Root) => void).call(tui, root);
		let current = row;
		let active = true;
		const header: Component = { invalidate() {}, render: (width) => (active ? headerLines(current, width) : []) };
		const stack = new VStack([
			{ component: header, basis: "auto", grow: 0, shrink: 0 },
			{ component: original, basis: "auto", grow: 1, shrink: 1, minSize: 0 },
		]);
		set(stack);
		const handle = {
			pinned: true,
			setRow(next: (width: number) => string) { current = next; },
			uninstall() {
				if (!active) return;
				active = false;
				installs.delete(tui);
				try { if (tui.layoutRoot === stack) set(original); } catch { /* host gone */ }
			},
		};
		installs.set(tui, handle);
		return handle;
	} catch {
		return NOT_PINNED;
	}
}
