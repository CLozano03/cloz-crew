import { basename } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { truncateToWidth, visibleWidth } from "@earendil-works/pi-tui";

// Footer: `cwd (branch)` left; extension statuses (usage from usage.ts) and model right.
// Uses documented ctx.ui.setFooter + footerData (pi 1.8 docs/extensions.md "Widgets, Status, and Footer").
export function footerLine(width: number, parts: { cwd: string; branch: string | null; model: string; statuses: string[] }, dim: (s: string) => string): string {
	const left = dim(`${parts.cwd}${parts.branch ? ` (${parts.branch})` : ""}`);
	const right = dim([...parts.statuses, parts.model].filter(Boolean).join(" · "));
	const gap = width - visibleWidth(left) - visibleWidth(right);
	return truncateToWidth(gap >= 1 ? left + " ".repeat(gap) + right : left, width, "…");
}

export default function footer(pi: ExtensionAPI): void {
	pi.on("session_start", (_event, ctx) => {
		if (!ctx.hasUI) return;
		ctx.ui.setFooter((tui, theme, data) => {
			const unsub = data.onBranchChange(() => tui.requestRender());
			return {
				dispose: unsub,
				invalidate() {},
				render: (width) => [footerLine(width, {
					cwd: basename(ctx.cwd) || ctx.cwd,
					branch: data.getGitBranch(),
					model: ctx.model?.id ?? "no-model",
					statuses: [...data.getExtensionStatuses().values()],
				}, (s) => theme.fg("dim", s))],
			};
		});
	});
}
