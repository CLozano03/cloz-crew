// /customize: the panel and the two files it writes (pi's user settings, herdr's config).
import { execFile } from "node:child_process";
import { readFileSync, realpathSync, renameSync, rmSync, statSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { Key, matchesKey, truncateToWidth, visibleWidth } from "@earendil-works/pi-tui";
import type { Theme } from "@earendil-works/pi-coding-agent";
import { promptBand } from "./band.ts";

export const PALETTES = [["tokyo-night", "Tokyo Night"], ["catppuccin", "Catppuccin"], ["kanagawa", "Kanagawa"], ["rose-pine", "Rosé Pine"]] as const;

/** Temp file and rename, on the symlink's target so the link survives. */
function writeAtomic(path: string, data: string, encoding: BufferEncoding) {
	const real = realpathSync(path);
	const temp = `${real}.${process.pid}.tmp`;
	try {
		writeFileSync(temp, data, { encoding, mode: statSync(real).mode });
		renameSync(temp, real);
	} finally {
		rmSync(temp, { force: true });
	}
}

/** Sets `theme` and `terminalTheme: false` (else pi-claude-code-ui forces `system`); throws on unreadable settings. */
export function saveTheme(path: string, theme: string) {
	let settings = {};
	try {
		settings = JSON.parse(readFileSync(path, "utf8"));
	} catch (error: any) {
		if (error.code !== "ENOENT") throw error;
		writeFileSync(path, "{}", { flag: "wx" });
	}
	writeAtomic(path, JSON.stringify({ ...settings, theme, terminalTheme: false }, null, 2) + "\n", "utf8");
}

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

/** Overlay: arrows / j k move and preview, Enter picks, Esc gives undefined. */
export class CustomizePanel {
	private cursor: number;
	private current: string | undefined;
	private themeOf: (name: string) => Theme | undefined;
	private preview: (name: string) => void;
	private done: (name: string | undefined) => void;
	constructor(current: string | undefined, themeOf: (name: string) => Theme | undefined, preview: (name: string) => void, done: (name: string | undefined) => void) {
		this.current = current; this.themeOf = themeOf; this.preview = preview; this.done = done;
		this.cursor = Math.max(0, PALETTES.findIndex(([name]) => name === current));
	}
	handleInput(data: string): void {
		const step = matchesKey(data, Key.up) || data === "k" ? -1 : matchesKey(data, Key.down) || data === "j" ? 1 : 0;
		if (step) {
			this.cursor = (this.cursor + step + PALETTES.length) % PALETTES.length;
			this.preview(PALETTES[this.cursor]![0]);
		} else if (matchesKey(data, Key.enter)) this.done(PALETTES[this.cursor]![0]);
		else if (matchesKey(data, Key.escape)) this.done(undefined);
	}
	render(width: number): string[] {
		const shown = this.themeOf(PALETTES[this.cursor]![0]);
		const fg = (role: Parameters<Theme["fg"]>[0], text: string) => shown?.fg(role, text) ?? text;
		const inner = Math.max(0, width - 4);
		const row = (s: string) => {
			const cut = truncateToWidth(s, inner, "…");
			return `${fg("border", "│")} ${cut}${" ".repeat(Math.max(0, inner - visibleWidth(cut)))} ${fg("border", "│")}`;
		};
		const palettes = PALETTES.map(([name, label], i) => {
			const theme = this.themeOf(name);
			const swatches = theme ? (["accent", "success", "warning", "error"] as const).map((c) => theme.fg(c, "██")).join(" ") : "";
			const mark = i === this.cursor ? fg("accent", "›") : name === this.current ? "●" : " ";
			return row(` ${mark} ${label.padEnd(16)} ${swatches}`);
		});
		const title = "─ Customize ";
		return [
			fg("border", `┌${title}${"─".repeat(Math.max(0, width - 2 - title.length))}┐`),
			row("Paleta"), ...palettes,
			row("Vista previa"),
			row(promptBand(" ❯ tu prompt con su franja", Math.min(inner, 30), shown)),
			row(` ${fg("success", "✔ DONE")} · 01-ticket`),
			row(fg("dim", "Enter aplica · Esc cancela")),
			fg("border", `└${"─".repeat(Math.max(0, width - 2))}┘`),
		].map((line) => truncateToWidth(line, width, ""));
	}
	invalidate(): void {}
}
