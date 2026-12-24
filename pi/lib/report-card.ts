/** Compact look of the cloz-* messages crew-inbox pushes. Display only: the content sent to the model is untouched. */
import { truncateToWidth, wrapTextWithAnsi } from "@earendil-works/pi-tui";
import { paint } from "./band.ts";

export interface Card {
	status: string;
	id: string;
	gist: string;
	human: boolean;
}

const YELLOW = "\x1b[48;5;220;38;5;16;1m";
const LOOK: Record<string, { icon: string; sgr?: string }> = {
	DONE: { icon: "✔", sgr: "\x1b[48;5;28;38;5;231;1m" },
	FAIL: { icon: "✖", sgr: "\x1b[48;5;124;38;5;231;1m" },
	DEAD: { icon: "✖", sgr: "\x1b[48;5;124;38;5;231;1m" },
	BLOCKED: { icon: "⚠", sgr: YELLOW },
	BUDGET: { icon: "⚠", sgr: YELLOW },
	DECIDE: { icon: "⚠", sgr: YELLOW },
};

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

export function renderCard(type: string, text: string, expanded: boolean, width: number): string[] {
	const card = parseCard(type, text);
	// whatever needs the human and has no colour of its own (queue, unmerged, unreadable report) is yellow
	const look = LOOK[card.status] ?? (card.human ? { icon: "⚠", sgr: YELLOW } : undefined);
	const title = `${look?.icon ?? "·"} ${card.status}${card.id ? ` · ${card.id}` : ""}`;
	// The leading block has the band's own colour. It also stops pi-claude-code-ui from rewriting a line-leading ✔ to ●.
	const block = look?.sgr?.replace(/.*48;5;(\d+).*/, "\x1b[38;5;$1m█") ?? "";
	const head = look?.sgr ? paint(truncateToWidth(`${block}${look.sgr} ${title}`, width), width, look.sgr) : `\x1b[2m${truncateToWidth(` ${title}`, width)}\x1b[22m`;
	if (expanded) return [head, ...wrapTextWithAnsi(text, width)];
	return [head, truncateToWidth(`  ${card.gist}`, width), `\x1b[2m${truncateToWidth("  (ctrl+o para ver todo)", width)}\x1b[22m`];
}
