// Prompt chrome adapted from gentle-pi's lib/shell-prompt.ts (MIT, see ../LICENSE-gentle-pi).
// Kept: `› ` arrow, titled top rule with a right-hand label. Dropped: the petal glyph (gentle-shell branding),
// queued state, hover panel button, float/background layouts. No timers.
import { truncateToWidth, visibleWidth } from "@earendil-works/pi-tui";
import { paint } from "./band.ts";

export const PROMPT_ARROW = "› ";
export const PROMPT_TITLE = "waiting for input";
export const PROMPT_TITLE_WORKING = "working";
/** Columns the arrow/indent consumes; the editor must lay out at `width - PROMPT_INDENT`. */
export const PROMPT_INDENT = PROMPT_ARROW.length;
const MIN_FRAME_WIDTH = 8;
const SCROLL_INDICATOR = /[↑↓] \d+ more/;
// eslint-disable-next-line no-control-regex
const stripAnsi = (s: string) => s.replace(/\x1b\[[0-9;]*m/g, "");

export type VimModeLabel = string;
export type Fg = (role: "accent" | "muted" | "dim" | "success" | "warning", text: string) => string;

const MODE_ROLE: Record<string, "warning" | "success" | "accent"> = { NORMAL: "warning", INSERT: "success", REPLACE: "warning" };

export function canFrame(width: number): boolean { return width >= MIN_FRAME_WIDTH; }

function topRule(width: number, border: (s: string) => string, fg: Fg, mode: VimModeLabel | undefined, info: string[], working: boolean): string {
	const left = `${border("─ ")}${fg("muted", working ? PROMPT_TITLE_WORKING : PROMPT_TITLE)} `;
	const right = [mode ? fg(MODE_ROLE[mode] ?? "accent", mode) : "", ...info.map((i) => fg("muted", i))].filter(Boolean).join(" · ");
	const tail = right ? ` ${right} ${border("─")}` : border("─");
	const fill = width - visibleWidth(left) - visibleWidth(tail);
	if (fill < 1) return border("─".repeat(width));
	return left + border("─".repeat(fill)) + tail;
}

/**
 * Re-frame pi Editor output rendered at `width - PROMPT_INDENT`: [topBorder, ...rows, bottomBorder, ...autocomplete].
 * `autocompleteHeight` is the number of trailing menu rows. Returns rows of exactly `width` columns
 * (cursor markers are zero-width and pass through untouched).
 */
export function framePrompt(lines: string[], width: number, o: { border: (s: string) => string; fg: Fg; mode?: VimModeLabel; working?: boolean; autocompleteHeight?: number }): string[] {
	const menu = Math.min(o.autocompleteHeight ?? 0, Math.max(0, lines.length - 2));
	const bottom = lines.length - 1 - menu;
	if (bottom < 1) return lines.map((l) => truncateToWidth(l, width, ""));
	const info = [lines[0], lines[bottom]].map((l) => stripAnsi(l!).match(SCROLL_INDICATOR)?.[0]).filter((s): s is string => !!s);
	const inner = width - PROMPT_INDENT;
	const row = (line: string, prefix: string) => {
		const clipped = truncateToWidth(line, inner, "");
		return prefix + clipped + " ".repeat(Math.max(0, inner - visibleWidth(clipped)));
	};
	const rows = lines.slice(1, bottom).map((l, i) => row(l, i === 0 ? PROMPT_ARROW : " ".repeat(PROMPT_INDENT))).map((l) => paint(l, width));
	const menuRows = lines.slice(bottom + 1).map((l) => row(l, " ".repeat(PROMPT_INDENT)));
	return [topRule(width, o.border, o.fg, o.mode, info, !!o.working), ...rows, " ".repeat(width), ...menuRows];
}
