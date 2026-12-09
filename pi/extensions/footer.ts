import { basename } from "node:path";
import type { ExtensionAPI, ExtensionContext, ReadonlyFooterDataProvider as ExtensionFooterData } from "@earendil-works/pi-coding-agent";
import { truncateToWidth, visibleWidth } from "@earendil-works/pi-tui";

// Header row (gentle-shell style, above the transcript): `cwd (branch)` left; session tokens/cost, context usage,
// extension statuses (usage.ts) and model right. The footer is replaced by an empty one so nothing shows twice.
// Uses documented ctx.ui.setHeader/setFooter (footerData is only handed to the footer factory, so it is captured
// there and read lazily by the header), ctx.getContextUsage() and ctx.sessionManager.getEntries() (pi 1.8 docs/extensions.md).
// Stats are computed on lifecycle events, never per frame.

/** Compact counts, same breakpoints as pi's default footer. */
export function formatTokens(n: number): string {
	if (n < 1000) return String(n);
	if (n < 10000) return `${(n / 1000).toFixed(1)}k`;
	if (n < 1_000_000) return `${Math.round(n / 1000)}k`;
	if (n < 10_000_000) return `${(n / 1_000_000).toFixed(1)}M`;
	return `${Math.round(n / 1_000_000)}M`;
}

export interface ContextInfo { tokens: number | null; contextWindow: number; percent: number | null }
type Role = "dim" | "warning" | "error";

/** `31.2k/1M (3.1%)`; `?/1M` while tokens are unknown (e.g. right after compaction). Warning >70%, error >90%. */
export function contextLabel(c: ContextInfo, fg: (role: Role, s: string) => string): string {
	const text = c.tokens == null || c.percent == null
		? `?/${formatTokens(c.contextWindow)}`
		: `${formatTokens(c.tokens)}/${formatTokens(c.contextWindow)} (${c.percent.toFixed(1)}%)`;
	return fg(c.percent != null && c.percent > 90 ? "error" : c.percent != null && c.percent > 70 ? "warning" : "dim", text);
}

export interface Totals { input: number; output: number; cost: number }

export function totalsLabel(t: Totals): string {
	return [t.input && `↑${formatTokens(t.input)}`, t.output && `↓${formatTokens(t.output)}`, t.cost && `$${t.cost.toFixed(3)}`].filter(Boolean).join(" ");
}

function sessionTotals(ctx: ExtensionContext): Totals {
	const t = { input: 0, output: 0, cost: 0 };
	for (const e of ctx.sessionManager.getEntries()) {
		const u = e.type === "usage" ? e.usage : e.type === "message" && e.message.role === "assistant" ? e.message.usage : undefined;
		if (!u) continue;
		t.input += u.input; t.output += u.output; t.cost += u.cost.total;
	}
	return t;
}

/** `context` is the already-colored context label; the rest is plain and dimmed here. */
export function headerLine(width: number, parts: { cwd: string; branch: string | null; model: string; statuses: string[]; totals?: string; context?: string }, dim: (s: string) => string): string {
	const left = dim(`${parts.cwd}${parts.branch ? ` (${parts.branch})` : ""}`);
	const plain = (s: string | undefined) => (s ? [dim(s)] : []);
	const right = [...plain(parts.totals), ...(parts.context ? [parts.context] : []), ...plain(parts.statuses.join(" · ")), ...plain(parts.model)].join(dim(" · "));
	const gap = width - visibleWidth(left) - visibleWidth(right);
	return truncateToWidth(gap >= 1 ? left + " ".repeat(gap) + right : left, width, "…");
}

export default function footer(pi: ExtensionAPI): void {
	let totals = "";
	let usage: ContextInfo | undefined;
	let redraw: (() => void) | undefined;
	const refresh = (ctx: ExtensionContext) => {
		totals = totalsLabel(sessionTotals(ctx));
		const u = ctx.getContextUsage();
		usage = u ? { tokens: u.tokens ?? null, contextWindow: u.contextWindow, percent: u.percent ?? null } : undefined;
		redraw?.();
	};
	for (const ev of ["turn_end", "agent_settled", "session_compact", "model_select"] as const) pi.on(ev, (_e, ctx) => refresh(ctx));
	pi.on("session_start", (_event, ctx) => {
		if (!ctx.hasUI) return;
		refresh(ctx);
		let data: ExtensionFooterData | undefined;
		ctx.ui.setFooter((tui, _theme, d) => {
			data = d;
			redraw = () => tui.requestRender();
			const unsub = d.onBranchChange(redraw);
			return { dispose: () => { unsub(); redraw = undefined; data = undefined; }, invalidate() {}, render: () => [] };
		});
		ctx.ui.setHeader((_tui, theme) => ({
			invalidate() {},
			render: (width) => [headerLine(width, {
				cwd: basename(ctx.cwd) || ctx.cwd,
				branch: data?.getGitBranch() ?? null,
				model: ctx.model?.id ?? "no-model",
				statuses: data ? [...data.getExtensionStatuses().values()] : [],
				totals,
				context: usage && contextLabel(usage, (role, s) => theme.fg(role, s)),
			}, (s) => theme.fg("dim", s))],
		}));
	});
}
