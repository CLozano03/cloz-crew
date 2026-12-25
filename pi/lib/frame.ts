// The window of /customize and the delete confirmation.
import { truncateToWidth, visibleWidth } from "@earendil-works/pi-tui";

/** Cut or padded to exactly `w` columns. */
export function fit(s: string, w: number): string {
	const cut = truncateToWidth(s, w, "…");
	return cut + " ".repeat(Math.max(0, w - visibleWidth(cut)));
}

/** Titled box, one rule between `sections`. Content gets `width - 4` columns. */
export function frame(title: string, sections: string[][], width: number, border: (s: string) => string): string[] {
	const rule = (l: string, name: string, r: string) => border(`${l}${name}${"─".repeat(Math.max(0, width - 2 - visibleWidth(name)))}${r}`);
	const line = (s: string) => `${border("│")} ${fit(s, Math.max(0, width - 4))} ${border("│")}`;
	return [
		rule("┌", `─ ${title} `, "┐"),
		...sections.flatMap((lines, i) => [...(i ? [rule("├", "", "┤")] : []), ...lines.map(line)]),
		rule("└", "", "┘"),
	].map((l) => truncateToWidth(l, width, ""));
}
