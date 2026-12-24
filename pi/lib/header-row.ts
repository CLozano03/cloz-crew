// Header row in gentle-shell's layout (visual language only, no brand). Tone escalation adapted from gentle-pi's
// lib/shell-gauge.ts (MIT, see ../LICENSE-gentle-pi); gauges use thin lines (`━` filled, `─` empty) because the
// `▰▱` parallelograms render as hollow boxes in common terminal fonts. Pure: no I/O, no timers.
import { truncateToWidth, visibleWidth } from "@earendil-works/pi-tui";
import type { Reading } from "./usage-panel.ts";

export type Role = "accent" | "dim" | "muted" | "border" | "warning" | "error";
export type Fg = (role: Role, text: string) => string;

/** Compact counts, same breakpoints as pi's default footer. */
export function formatTokens(n: number): string {
	if (n < 1000) return String(n);
	if (n < 10000) return `${(n / 1000).toFixed(1)}k`;
	if (n < 1_000_000) return `${Math.round(n / 1000)}k`;
	if (n < 10_000_000) return `${(n / 1_000_000).toFixed(1)}M`;
	return `${Math.round(n / 1_000_000)}M`;
}

export interface Totals { input: number; output: number; cost: number }

export function tokensLabel(t: Totals): string {
	return [t.input && `↑${formatTokens(t.input)}`, t.output && `↓${formatTokens(t.output)}`].filter(Boolean).join(" ");
}

/** Most-used subscription window; a rejected status counts as 100%. */
export function usagePercent(r: Reading | undefined): number | null {
	if (!r || !r.windows.length) return null;
	return r.status === "rejected" ? 100 : Math.max(...r.windows.map((w) => w.percent));
}

export interface HeaderData {
	cwd: string; // already `~`-shortened
	branch: string | null;
	dirty: number;
	model: string;
	thinking?: string;
	ctxPercent: number | null;
	cost: number | null; // null = hidden
	tokens?: string;
	usage: number | null;
	crew?: { text: string; urgent: boolean }; // passive dashboard summary, see crew-line.ts
}

const toneOf = (p: number | null): Role => (p == null ? "dim" : p > 90 ? "error" : p > 70 ? "warning" : "accent");

function gauge(p: number | null, cells: number, fg: Fg): string {
	const filled = Math.round((Math.max(0, Math.min(100, p ?? 0)) / 100) * cells);
	return (filled ? fg(toneOf(p), "━".repeat(filled)) : "") + fg("dim", "─".repeat(cells - filled));
}

interface Level { hint: boolean; tokens: boolean; basename: boolean; cells: number; thinking: boolean; bar: boolean; model: boolean }
const FULL: Level = { hint: true, tokens: true, basename: false, cells: 8, thinking: true, bar: true, model: true };
// Degradation order from the ticket; each step keeps the previous ones.
const LEVELS: Level[] = [FULL];
for (const patch of [{ hint: false }, { tokens: false }, { basename: true }, { cells: 4 }, { thinking: false }, { bar: false }, { model: false }] as Partial<Level>[]) {
	LEVELS.push({ ...LEVELS[LEVELS.length - 1]!, ...patch });
}

function groups(d: HeaderData, l: Level, fg: Fg): { left: string; right: string } {
	const sep = fg("dim", " ◆ ");
	const path = l.basename ? d.cwd.split("/").filter(Boolean).pop() ?? d.cwd : d.cwd;
	const place = [fg("dim", path), d.branch && fg("accent", d.branch), d.dirty > 0 && fg("warning", `±${d.dirty}`)].filter(Boolean).join(" ");
	const what = [l.model && fg("muted", d.model), l.thinking && d.thinking && fg("accent", d.thinking)].filter(Boolean).join(fg("dim", " · "));
	const left = [place, what].filter(Boolean).join(sep);

	const ctx = `${fg("dim", "ctx")} ${gauge(d.ctxPercent, l.cells, fg)} ${fg(toneOf(d.ctxPercent), d.ctxPercent == null ? "?" : `${Math.round(d.ctxPercent)}%`)}`;
	const use = d.usage == null ? "" : [fg("dim", "usage"), l.bar && gauge(d.usage, l.cells, fg), fg(toneOf(d.usage), `${Math.round(d.usage)}%`), l.hint && fg("dim", "· alt+u")].filter(Boolean).join(" ");
	const crew = l.bar && d.crew && fg(d.crew.urgent ? "warning" : "muted", d.crew.text);
	const right = [crew, l.tokens && d.tokens && fg("dim", d.tokens), ctx, d.cost != null && fg("dim", `$${d.cost.toFixed(3)}`), use].filter(Boolean).join(sep);
	return { left, right };
}

/** One row that never exceeds `width` columns, with a 1-column margin on each side when there is room. */
export function headerRow(width: number, d: HeaderData, fg: Fg): string {
	const margin = width >= 10 ? 1 : 0;
	const inner = width - 2 * margin;
	const edge = " ".repeat(margin);
	let g = groups(d, LEVELS[0]!, fg);
	for (const l of LEVELS) {
		g = groups(d, l, fg);
		const gap = inner - visibleWidth(g.left) - visibleWidth(g.right);
		if (gap >= 1) return edge + g.left + " ".repeat(gap) + g.right + edge;
	}
	return edge + truncateToWidth(g.left, inner, "…") + edge;
}
