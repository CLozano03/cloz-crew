/** Renderers for the messages of crew-inbox.ts (lib/report-card.ts). Ctrl+O expands. */
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { renderCard } from "../lib/report-card.ts";

export default function reportCards(pi: ExtensionAPI) {
	for (const type of ["cloz-report", "cloz-queue", "cloz-blocked", "cloz-dead", "cloz-budget", "cloz-heartbeat"])
		pi.registerMessageRenderer(type, (message, { expanded }, theme) => {
			if (typeof message.content !== "string") return undefined; // pi's default look
			const text = message.content;
			return { render: (width: number) => renderCard(type, text, expanded, width, theme), invalidate() {} };
		});
}
