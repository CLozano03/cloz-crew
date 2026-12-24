/**
 * The band behind prompts, in the active theme's colours: searchMatchBg, because pi-claude-code-ui makes userMessageBg
 * transparent on the live theme, and selectedBg is too strong a panel for the dim text of selectors. The `system` theme has no panel colours under herdr, so it gets a fixed pair.
 */
import { visibleWidth } from "@earendil-works/pi-tui";
import type { Theme } from "@earendil-works/pi-coding-agent";

export const BAND = "\x1b[48;5;24;38;5;231m";

/** A theme with colours of its own (not `system`, not absent). */
export const ownColors = (theme?: Theme): theme is Theme => !!theme && theme.name !== "system";

export const bandOf = (theme?: Theme): string => (ownColors(theme) ? theme.getBgAnsi("searchMatchBg") + theme.getFgAnsi("userMessageText") : BAND);

/** Full-width band; reapplied after the resets inside the line, so a cursor or a coloured token keeps it. */
export function paint(line: string, width: number, open: string = BAND): string {
	const pad = " ".repeat(Math.max(0, width - visibleWidth(line)));
	return `${open}${line.replace(/\x1b\[(?:0|39|49)?m/g, (reset) => reset + open)}${pad}\x1b[0m`;
}

/** A sent prompt: the line's own colours are dropped so nothing inside the band is unreadable. */
export const promptBand = (line: string, width: number, theme?: Theme): string =>
	paint(line.replace(/\x1b\[(?:[34]8;5;\d+|[34]8;2;\d+;\d+;\d+|[34]9)m/g, ""), width, bandOf(theme));
