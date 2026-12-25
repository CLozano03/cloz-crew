import { execFile } from "node:child_process";
import { homedir } from "node:os";
import type { ExtensionAPI, ExtensionContext, ReadonlyFooterDataProvider as ExtensionFooterData } from "@earendil-works/pi-coding-agent";
import { headerRow, tokensLabel, usagePercent, type Totals } from "../lib/header-row.ts";
import { installPinnedHeader, type PinnedHeader } from "../lib/pinned-header.ts";
import { crewLine, type CrewLine } from "../lib/crew-line.ts";
import { loadPrefs, prefs } from "../lib/prefs.ts";
import { usageState } from "../lib/usage-state.ts";

// Header row (gentle-shell style, above the transcript); layout lives in lib/header-row.ts. The footer is replaced
// by an empty one so nothing shows twice. Uses documented ctx.ui.setHeader/setFooter (footerData is only handed to
// the footer factory, so it is captured there), ctx.getContextUsage(), ctx.sessionManager.getEntries() and
// pi.getThinkingLevel() (pi 1.8 docs/extensions.md). Stats and the git dirty count are computed on lifecycle
// events (async, cached), never per frame.

function sessionTotals(ctx: ExtensionContext): Totals {
	const t = { input: 0, output: 0, cost: 0 };
	for (const e of ctx.sessionManager.getEntries()) {
		const u = e.type === "usage" ? e.usage : e.type === "message" && e.message.role === "assistant" ? e.message.usage : undefined;
		if (!u) continue;
		t.input += u.input; t.output += u.output; t.cost += u.cost.total;
	}
	return t;
}

export function shortPath(cwd: string, home = homedir()): string {
	return home && (cwd === home || cwd.startsWith(`${home}/`)) ? `~${cwd.slice(home.length)}` : cwd;
}

/** Number of changed files from `git status --porcelain`; 0 on any error (e.g. not a git repo). */
export function countDirty(cwd: string): Promise<number> {
	return new Promise((resolve) => {
		execFile("git", ["status", "--porcelain"], { cwd, timeout: 2000 }, (err, stdout) => resolve(err ? 0 : stdout.split("\n").filter(Boolean).length));
	});
}

export default function footer(pi: ExtensionAPI): void {
	loadPrefs();
	let totals: Totals = { input: 0, output: 0, cost: 0 };
	let ctxPercent: number | null = null;
	let thinking: string | undefined;
	let dirty = 0;
	let redraw: (() => void) | undefined;
	let pinned: PinnedHeader | undefined;
	let crew: CrewLine | null = null;
	let crewTimer: ReturnType<typeof setInterval> | undefined;
	// Passive: polls the dashboard (cloz-panel) every 15 s; down or absent = no segment. Never starts a turn. Workers skip it.
	const pollCrew = () => fetch(`http://127.0.0.1:${process.env.CLOZ_DASHBOARD_PORT ?? 8780}/overview`, { signal: AbortSignal.timeout(1500) })
		.then((r) => r.json()).then((o) => crewLine(o), () => null).then((c) => { if (JSON.stringify(c) !== JSON.stringify(crew)) { crew = c; redraw?.(); } });
	const refreshDirty = (cwd: string) => { void countDirty(cwd).then((n) => { dirty = n; redraw?.(); }); };
	const refresh = (ctx: ExtensionContext) => {
		totals = sessionTotals(ctx);
		ctxPercent = ctx.getContextUsage()?.percent ?? null;
		thinking = pi.getThinkingLevel();
		redraw?.();
	};
	for (const ev of ["turn_end", "agent_settled", "session_compact", "model_select", "thinking_level_select"] as const) pi.on(ev, (_e, ctx) => refresh(ctx));
	for (const ev of ["turn_end", "agent_settled"] as const) pi.on(ev, (_e, ctx) => refreshDirty(ctx.cwd));
	pi.on("session_shutdown", () => { pinned?.uninstall(); pinned = undefined; clearInterval(crewTimer); crewTimer = undefined; });
	pi.on("session_start", (_event, ctx) => {
		if (!ctx.hasUI) return;
		refresh(ctx);
		refreshDirty(ctx.cwd);
		if (!process.env.CLOZ_WORKER && !crewTimer) { void pollCrew(); crewTimer = setInterval(() => void pollCrew(), 15_000); crewTimer.unref(); }
		let data: ExtensionFooterData | undefined;
		ctx.ui.setFooter((tui, _theme, d) => {
			data = d;
			redraw = () => tui.requestRender();
			const unsub = d.onBranchChange(() => { refreshDirty(ctx.cwd); redraw?.(); });
			return { dispose: () => { unsub(); redraw = undefined; data = undefined; }, invalidate() {}, render: () => [] };
		});
		ctx.ui.setHeader((tui, theme) => {
			const row = (width: number) => headerRow(width, {
				cwd: shortPath(ctx.cwd),
				branch: data?.getGitBranch() ?? null,
				dirty,
				model: ctx.model?.id ?? "no-model",
				thinking: thinking && thinking !== "off" ? thinking : undefined,
				ctxPercent,
				cost: prefs.barCost ? totals.cost : null,
				tokens: prefs.barTokens ? tokensLabel(totals) : undefined,
				usage: prefs.barUsage ? usagePercent(usageState.reading) : null,
				crew: (prefs.barCrew && crew) || undefined,
			}, (role, s) => theme.fg(role, s));
			// Fullscreen + audited pi-tui: row 0 is reserved (never scrolls) and setHeader renders nothing.
			// Otherwise the header is the regular (scrolling) setHeader component.
			pinned?.uninstall();
			const mine = pinned = installPinnedHeader(tui, row);
			return { invalidate() {}, dispose: () => { mine.uninstall(); if (pinned === mine) pinned = undefined; }, render: (width) => (mine.pinned ? [] : [row(width)]) };
		});
	});
}
