// Usage panel adapted from gentle-pi's lib/shell-usage-view.ts (MIT, see ../LICENSE-gentle-pi): framed overlay,
// bars + reset times, key hints. Dropped: petal title, mouse hover, multi-provider rows. Refresh (key r) is ours: the panel
// itself never touches the network, the owner passes `refresh`/`state` in.
import { Key, matchesKey, truncateToWidth, visibleWidth } from "@earendil-works/pi-tui";

export interface Reading { at: number; status?: string; windows: { label: string; percent: number; resetAt?: number }[] }
export type RefreshState = "idle" | "refreshing" | "failed";
export type PanelFg = (role: "border" | "accent" | "dim" | "muted" | "success" | "warning" | "error", text: string) => string;

const BAR = 20;

export function until(ms: number, now: number): string {
	const m = Math.max(0, Math.round((ms - now) / 60000));
	return m >= 1440 ? `${Math.floor(m / 1440)}d ${Math.floor((m % 1440) / 60)}h` : `${Math.floor(m / 60)}h ${m % 60}m`;
}

const fit = (s: string, w: number) => { const c = truncateToWidth(s, w, "…"); return c + " ".repeat(Math.max(0, w - visibleWidth(c))); };

/** Body rows of the panel (unframed). */
export function usageBody(r: Reading | undefined, now: number, fg: PanelFg, state: RefreshState = "idle"): string[] {
	if (!r) return [fg("muted", state === "refreshing" ? "Fetching usage…" : "No usage yet: press r to fetch (or it arrives with the first Anthropic reply).")];
	const rows = r.windows.map((w) => {
		const filled = Math.min(BAR, Math.max(0, Math.round(w.percent / 5)));
		const role = w.percent > 90 ? "error" : w.percent > 70 ? "warning" : "success";
		return `${w.label.padEnd(8)} ${fg(role, "█".repeat(filled))}${fg("dim", "░".repeat(BAR - filled))} ${w.percent.toFixed(0).padStart(3)}%` + (w.resetAt ? fg("muted", `  resets in ${until(w.resetAt, now)}`) : "");
	});
	const age = Math.max(0, Math.round((now - r.at) / 60000));
	return [...rows, "", (r.status === "rejected" ? fg("error", "LIMIT REACHED") + fg("dim", " · ") : "") + fg("dim", `updated ${age}m ago`) + (state === "refreshing" ? fg("accent", " · refreshing…") : state === "failed" ? fg("warning", " · refresh failed, showing last reading") : "")];
}

/** Framed panel: `╭─ Subscriptions ─╮ … │ esc close │ ╰─╯`; every row is exactly `width` columns. */
export function usagePanel(r: Reading | undefined, width: number, now: number, fg: PanelFg, state: RefreshState = "idle"): string[] {
	const inner = Math.max(2, width - 2);
	const edge = (s: string) => `${fg("border", "│")} ${fit(s, inner - 2)} ${fg("border", "│")}`;
	const title = "Subscriptions";
	const top = fg("border", "╭─ ") + fg("accent", title) + fg("border", ` ${"─".repeat(Math.max(0, inner - title.length - 3))}╮`);
	const hints = `${fg("accent", "r")} ${fg("dim", "refresh")} ${fg("dim", "·")} ${fg("accent", "esc")} ${fg("dim", "close")}`;
	return [truncateToWidth(top, width, ""), ...usageBody(r, now, fg, state).map(edge), edge(hints), fg("border", `╰${"─".repeat(inner)}╯`)].map((l) => truncateToWidth(l, width, ""));
}

/** Overlay component: reads the latest reading on every render; r asks the owner to refresh; Esc/Enter/q close. */
export class UsagePanel {
	private reading: () => Reading | undefined;
	private fg: PanelFg;
	private onClose: () => void;
	private now: () => number;
	private refresh?: () => void;
	private state: () => RefreshState;
	constructor(reading: () => Reading | undefined, fg: PanelFg, onClose: () => void, now: () => number = Date.now,
		opts: { refresh?: () => void; state?: () => RefreshState } = {}) {
		this.reading = reading; this.fg = fg; this.onClose = onClose; this.now = now; this.refresh = opts.refresh; this.state = opts.state ?? (() => "idle");
	}
	handleInput(data: string): void {
		if (matchesKey(data, Key.escape) || matchesKey(data, Key.enter) || data === "q") this.onClose();
		else if (data === "r") this.refresh?.();
	}
	render(width: number): string[] { return usagePanel(this.reading(), width, this.now(), this.fg, this.state()); }
	invalidate(): void {}
}
