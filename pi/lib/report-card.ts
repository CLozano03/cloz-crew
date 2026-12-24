/** Compact look of the cloz-* messages crew-inbox pushes. Display only: the content sent to the model is untouched. */
import { truncateToWidth, wrapTextWithAnsi } from "@earendil-works/pi-tui";
import type { Theme } from "@earendil-works/pi-coding-agent";
import { ownColors, paint } from "./band.ts";

export interface Card {
	status: string;
	id: string;
	gist: string;
	human: boolean;
}

type Tone = "success" | "error" | "warning";
// fixed 256-colour bands, only for the `system` theme
const FIXED: Record<Tone, string> = { success: "28;38;5;231", error: "124;38;5;231", warning: "220;38;5;16" };
const LOOK: Record<string, { icon: string; tone: Tone }> = {
	DONE: { icon: "✔", tone: "success" },
	FAIL: { icon: "✖", tone: "error" },
	DEAD: { icon: "✖", tone: "error" },
	BLOCKED: { icon: "⚠", tone: "warning" },
	BUDGET: { icon: "⚠", tone: "warning" },
	DECIDE: { icon: "⚠", tone: "warning" },
};

/** The band's opening escape, and the `█` of the same colour that leads it. */
function bandFor(tone: Tone, theme?: Theme): { open: string; block: string } {
	// reverse video: the theme's colour fills the band and the terminal's background writes on it
	if (ownColors(theme)) return { open: `${theme.getFgAnsi(tone)}\x1b[7;1m`, block: `${theme.getFgAnsi(tone)}█` };
	return { open: `\x1b[48;5;${FIXED[tone]};1m`, block: `\x1b[38;5;${FIXED[tone].split(";")[0]}m█` };
}

export function parseCard(type: string, text: string): Card {
	const lines = text.split("\n").map((l) => l.trim()).filter(Boolean);
	// "Queue: ..." is not a worker id
	const id = type === "cloz-queue" ? "" : (/^(?:Worker (\S+)|(\S+): )/.exec(lines[0] ?? "")?.slice(1).find(Boolean) ?? "");
	if (type !== "cloz-report") {
		const human = type === "cloz-blocked" || type === "cloz-dead" || type === "cloz-budget" || /NOTIFY HUMAN|decision filed/i.test(text);
		const status = type === "cloz-heartbeat" ? (human ? "DECIDE" : "HEARTBEAT") : type.slice("cloz-".length).toUpperCase();
		return { status, id, gist: lines[0] ?? "", human };
	}
	const failed = /reported but finish\.sh failed[^:]*: *(.*)/.exec(lines[0] ?? "");
	if (failed) return { status: "FAIL", id, gist: failed[1]!, human: true };
	// finish.sh appends its own BLOCKED after the worker's STATUS: the worst one wins
	const all = lines.map((l) => /^STATUS: *(DONE|FAIL|BLOCKED)/.exec(l)?.[1]);
	const status = ["BLOCKED", "FAIL", "DONE"].find((s) => all.includes(s)) ?? "REPORT";
	// a DONE that finish.sh could not or did not merge is never green
	const unmerged = status === "DONE" ? lines.find((l) => l.startsWith("NOT MERGED:")) : undefined;
	if (unmerged) return { status: "NOT MERGED", id, gist: unmerged, human: true };
	const policy = lines.map((l) => /^STATUS: *BLOCKED \(policy: *(.*)\)$/.exec(l)?.[1]).find(Boolean);
	if (policy) return { status, id, gist: policy, human: true };
	const n = lines.findIndex((l) => l.startsWith("NOTES:"));
	const gist = n >= 0 ? lines[n]!.slice("NOTES:".length).trim() || lines[n + 1] : lines.slice(1).find((l) => !l.startsWith("STATUS:"));
	return { status, id, gist: gist ?? "", human: status !== "DONE" };
}

export function renderCard(type: string, text: string, expanded: boolean, width: number, theme?: Theme): string[] {
	const card = parseCard(type, text);
	// whatever needs the human and has no colour of its own (queue, unmerged, unreadable report) is yellow
	const look = LOOK[card.status] ?? (card.human ? { icon: "⚠", tone: "warning" as const } : undefined);
	const title = `${look?.icon ?? "·"} ${card.status}${card.id ? ` · ${card.id}` : ""}`;
	// The leading block has the band's own colour. It also stops pi-claude-code-ui from rewriting a line-leading ✔ to ●.
	const band = look && bandFor(look.tone, theme);
	const head = band ? paint(truncateToWidth(`${band.block}${band.open} ${title}`, width), width, band.open) : `\x1b[2m${truncateToWidth(` ${title}`, width)}\x1b[22m`;
	if (expanded) return [head, ...wrapTextWithAnsi(text, width)];
	return [head, truncateToWidth(`  ${card.gist}`, width), `\x1b[2m${truncateToWidth("  (ctrl+o para ver todo)", width)}\x1b[22m`];
}
