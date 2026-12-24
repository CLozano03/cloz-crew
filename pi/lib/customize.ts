// /customize: the panel and the two files it writes (pi's user settings, herdr's config).
import { execFile } from "node:child_process";
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { type Component, Input, Key, matchesKey } from "@earendil-works/pi-tui";
import type { ExtensionUIContext, Theme } from "@earendil-works/pi-coding-agent";
import { promptBand } from "./band.ts";
import { fit, frame } from "./frame.ts";
import { filterList } from "./filter-list.ts";
import { mergeJson, writeAtomic } from "./json-file.ts";

export const PALETTES = [["tokyo-night", "Tokyo Night"], ["catppuccin", "Catppuccin"], ["kanagawa", "Kanagawa"], ["rose-pine", "Rosé Pine"]] as const;

/** Sets `theme` and `terminalTheme: false` (else pi-claude-code-ui forces `system`); throws on unreadable settings. */
export const saveTheme = (path: string, theme: string) => mergeJson(path, { theme, terminalTheme: false });

/** Replaces the value of `name` inside `[theme]`, nothing else. latin1 keeps every other byte as it was. */
function renameHerdrTheme(path: string, name: string): string | undefined {
	const text = readFileSync(path, "latin1");
	let inTheme = false, offset = 0;
	for (const line of text.split("\n")) {
		if (/^\s*\[/.test(line)) inTheme = /^\s*\[theme\]\s*(#.*)?\r?$/.test(line);
		const m = inTheme && line.match(/^(\s*name\s*=\s*(["']))(.*?)\2/);
		if (m) {
			const at = offset + m[1]!.length;
			writeAtomic(path, text.slice(0, at) + name + text.slice(at + m[3]!.length), "latin1");
			return m[3];
		}
		offset += line.length + 1;
	}
	return undefined;
}

export const herdrConfig = () => process.env.HERDR_CONFIG_PATH ?? join(homedir(), ".config", "herdr", "config.toml");

/** `reload-config` can exit 0 and still report `"status":"failed"`. */
const reloadHerdr = () => new Promise<boolean>((resolve) => {
	execFile("herdr", ["server", "reload-config"], { timeout: 10_000 }, (error, stdout) => resolve(!error && !/"status"\s*:\s*"failed"/.test(stdout)));
});

/** Returns a notice when herdr did not change, undefined when it did. Never creates a config. */
export async function setHerdrTheme(name: string, path = herdrConfig(), reload = reloadHerdr): Promise<string | undefined> {
	const unchanged = (why: string) => `herdr no cambió: ${why}`;
	try {
		const old = renameHerdrTheme(path, name);
		if (old === undefined) return unchanged(`no hay \`name\` en [theme] de ${path}`);
		if (await reload()) return undefined;
		renameHerdrTheme(path, old);
		return unchanged("falló `herdr server reload-config`");
	} catch (error: any) {
		return unchanged(error.message);
	}
}

/** One line of the panel: a setting with `choices`, or something to `run`. */
export interface Row {
	category: string;
	label: string;
	hint: string;
	choices?: { value: unknown; label: string }[];
	get?: () => unknown;
	/** Left / right: applies (or previews) the value. */
	set?: (value: any) => void;
	/** Enter: runs it, then the rows are read again; `close` shuts the panel first. */
	run?: () => unknown;
	close?: boolean;
}

const LEFT = 10, LABEL = 17, VISIBLE = 9;

/** Overlay: up/down or j/k move, Tab / Ctrl+N and Shift+Tab / Ctrl+P jump category, left/right or h/l change the value, Enter runs, Esc closes. */
export class CustomizePanel {
	private cursor = 0;
	private source: () => Row[];
	private rows: Row[];
	private categories: string[];
	private theme: () => Theme | undefined;
	private done: (after?: () => unknown) => void;
	private guests: Component[] = []; // the last one is in front
	constructor(source: () => Row[], theme: () => Theme | undefined, done: (after?: () => unknown) => void) {
		this.source = source; this.rows = source(); this.theme = theme; this.done = done;
		this.categories = [...new Set(this.rows.map((r) => r.category))];
	}
	/** `ui` dialogs drawn inside this panel, so a flow written for `ctx.ui` runs here unchanged. */
	dialogs(ui: ExtensionUIContext, tui: any, kb: any) {
		type Options = { signal?: AbortSignal; start?: string; value?: string };
		const custom = <T>(factory: (tui: any, theme: Theme, kb: any, done: (value: T) => void) => any, options?: Options) => new Promise<T>((resolve, reject) => {
			let guest: any, closed = false;
			const done = (value: T) => {
				if (closed) return;
				closed = true;
				this.guests = this.guests.filter((g) => g !== guest);
				if (!this.guests.length) this.refresh();
				guest?.dispose?.();
				resolve(value);
				tui.requestRender();
			};
			options?.signal?.addEventListener("abort", () => done(undefined as T), { once: true });
			const show = (made: any) => {
				guest = made;
				if (closed) return guest.dispose?.();
				if ("focused" in guest) guest.focused = true;
				this.guests.push(guest);
				tui.requestRender();
			};
			const made = factory(tui, ui.theme, kb, done);
			if (typeof made?.then === "function") made.then(show, reject);
			else show(made);
		});
		const select = (title: string, choices: string[], options?: Options) =>
			custom<string | undefined>((_t, theme, keys, done) => filterList(title, choices, theme, keys, done, { visible: VISIBLE, start: options?.start }), options);
		/** `options.value` is the text to edit; the placeholder only shows. */
		const input = (title: string, placeholder = "", options?: Options) => custom<string | undefined>((_t, theme, _k, done) => {
			const field = new Input();
			field.focused = true;
			field.setValue(options?.value ?? "");
			field.handleInput("\x05"); // Ctrl+E: cursor at the end
			field.onSubmit = done;
			field.onEscape = () => done(undefined);
			return { render: (w: number) => [theme.fg("accent", title), theme.fg("dim", placeholder), ...field.render(w)], handleInput: (d: string) => field.handleInput(d), invalidate() {} };
		}, options);
		const confirm = async (title: string, message: string, options?: Options) => (await select(`${title}: ${message}`, ["No", "Sí"], options)) === "Sí";
		return { custom, select, input, confirm, notify: ui.notify.bind(ui) };
	}
	/** From now on, whatever any extension opens through `ui` (one object, shared by all) is drawn in this panel. Returns the undo. */
	lend(ui: ExtensionUIContext, tui: any, kb: any): () => void {
		const { custom, select, input, confirm } = this.dialogs(ui, tui, kb);
		const own = Object.getOwnPropertyDescriptors(ui);
		const lent: any = { custom, select, input, confirm };
		for (const key of Object.keys(lent)) Object.defineProperty(ui, key, { value: lent[key], configurable: true, writable: true });
		return () => {
			for (const key of Object.keys(lent)) if (own[key]) Object.defineProperty(ui, key, own[key]!); else delete (ui as any)[key];
		};
	}
	private refresh() {
		this.rows = this.source();
		this.cursor = Math.min(this.cursor, this.rows.length - 1);
	}
	private jump(step: number) {
		const n = this.categories.length;
		const next = this.categories[(this.categories.indexOf(this.rows[this.cursor]!.category) + step + n) % n];
		this.cursor = this.rows.findIndex((r) => r.category === next);
	}
	private change(step: number) {
		const { choices, get, set } = this.rows[this.cursor]!;
		if (!choices?.length) return;
		const at = choices.findIndex((c) => c.value === get!());
		set!(choices[at < 0 ? 0 : (at + step + choices.length) % choices.length]!.value);
	}
	handleInput(data: string): void {
		const guest = this.guests.at(-1);
		if (guest) return void guest.handleInput?.(data);
		const is = (key: Parameters<typeof matchesKey>[1], letter?: string) => matchesKey(data, key) || data === letter;
		const n = this.rows.length, row = this.rows[this.cursor]!;
		if (is(Key.up, "k")) this.cursor = (this.cursor + n - 1) % n;
		else if (is(Key.down, "j")) this.cursor = (this.cursor + 1) % n;
		else if (is(Key.shift("tab")) || is(Key.ctrl("p"))) this.jump(-1);
		else if (is(Key.tab) || is(Key.ctrl("n"))) this.jump(1);
		else if (is(Key.left, "h")) this.change(-1);
		else if (is(Key.right, "l")) this.change(1);
		else if (is(Key.escape)) this.done();
		else if (is(Key.enter)) {
			if (!row.run) this.change(1);
			else if (row.close) this.done(row.run);
			else void Promise.resolve(row.run()).then(() => this.refresh());
		}
	}
	render(width: number): string[] {
		const theme = this.theme();
		const fg = (role: Parameters<Theme["fg"]>[0], text: string) => theme?.fg(role, text) ?? text;
		const inner = Math.max(0, width - 4);
		const box = (...sections: string[][]) => frame("Customize", sections, width, (s) => fg("border", s));
		const guest = this.guests.at(-1);
		if (guest) {
			const lines = [...guest.render(inner)];
			while (lines.length < VISIBLE + 4) lines.push("");
			return box(lines);
		}
		const current = this.rows[this.cursor]!;
		const value = ({ choices, get }: Row) => {
			if (!choices) return "";
			const now = get!();
			if (choices.length > 3) return `‹ ${fg("accent", choices.find((c) => c.value === now)?.label ?? String(now ?? "?"))} ›`;
			return choices.map((c) => (c.value === now ? fg("accent", `● ${c.label}`) : fg("dim", `  ${c.label}`))).join(" ");
		};
		const mine = this.rows.filter((r) => r.category === current.category);
		const from = Math.max(0, Math.min(mine.indexOf(current) - VISIBLE + 2, mine.length - VISIBLE));
		const body = Array.from({ length: VISIBLE }, (_, i) => {
			const cat = this.categories[i], row = mine[from + i];
			const left = cat ? (cat === current.category ? fg("accent", `› ${cat}`) : `  ${cat}`) : "";
			const more = (i === 0 && from > 0) || (i === VISIBLE - 1 && from + VISIBLE < mine.length);
			const right = !row ? "" : more ? fg("dim", "  …") : `${row === current ? fg("accent", "›") : " "} ${row.choices ? fit(row.label, LABEL) : row.label} ${value(row)}`;
			return `${fit(left, LEFT)} ${fg("border", "│")} ${right}`;
		});
		return box(body, [
			fg("muted", current.hint),
			`${promptBand(" ❯ tu prompt con su franja", Math.min(inner, 30), theme)}  ${fg("success", "✔ DONE")} · 01-ticket`,
			fg("dim", "↑↓ mover · ^N/^P categoría · ←→ cambiar · Enter · Esc"),
		]);
	}
	invalidate(): void {}
}
