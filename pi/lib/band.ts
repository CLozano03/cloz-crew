/**
 * The band behind prompts. Fixed background AND text colour on purpose: when the terminal does not report its colours
 * (herdr), the system theme has no distinct userMessageBg, and only an explicit pair reads on dark and light alike.
 */
import { visibleWidth } from "@earendil-works/pi-tui";

export const BAND = "\x1b[48;5;24;38;5;231m";

/** Full-width band; reapplied after the resets inside the line, so a cursor or a coloured token keeps it. */
export function paint(line: string, width: number, open: string = BAND): string {
	const pad = " ".repeat(Math.max(0, width - visibleWidth(line)));
	return `${open}${line.replace(/\x1b\[(?:0|39|49)?m/g, (reset) => reset + open)}${pad}\x1b[0m`;
}

/** A sent prompt: the theme's own colours are dropped so nothing inside the band is unreadable. */
export const promptBand = (line: string, width: number): string =>
	paint(line.replace(/\x1b\[(?:[34]8;5;\d+|[34]8;2;\d+;\d+;\d+|[34]9)m/g, ""), width);
