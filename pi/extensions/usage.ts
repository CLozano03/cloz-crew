import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { UsagePanel, type Reading } from "../lib/usage-panel.ts";
import { usageState } from "../lib/usage-state.ts";

// Claude Pro/Max sends per-window utilization (0..1) and reset (unix seconds) on every
// response; there is no usage endpoint. Based on gentle-pi's parseAnthropicHeaders (MIT).
const PREFIX = "anthropic-ratelimit-unified-";
const WINDOWS = [["5h", "5 hours"], ["7d", "7 days"]] as const;
const STORE = join(process.env.PI_CODING_AGENT_DIR ?? join(homedir(), ".pi", "agent"), "usage.json");


function parse(headers: Record<string, string>): Reading | undefined {
	const windows: Reading["windows"] = [];
	for (const [key, label] of WINDOWS) {
		const fraction = Number.parseFloat(headers[`${PREFIX}${key}-utilization`] ?? "");
		if (!Number.isFinite(fraction)) continue;
		const reset = Number.parseInt(headers[`${PREFIX}${key}-reset`] ?? "", 10);
		windows.push({ label, percent: fraction * 100, resetAt: Number.isFinite(reset) ? reset * 1000 : undefined });
	}
	return windows.length ? { at: Date.now(), status: headers[`${PREFIX}status`], windows } : undefined;
}

const short = (r: Reading) => `${r.status === "rejected" ? "LIMIT " : ""}` + r.windows.map((w) => `${w.label.split(" ")[0]![0]}${w.label.includes("hours") ? "h" : "d"} ${w.percent.toFixed(0)}%`).join(" · ");

export default function usage(pi: ExtensionAPI): void {
	let last: Reading | undefined;
	try { last = JSON.parse(readFileSync(STORE, "utf8")) as Reading; usageState.reading = last; } catch { /* no previous reading */ }

	pi.on("session_start", (_e, ctx) => { if (last) ctx.ui.setStatus("usage", short(last)); });

	pi.on("after_provider_response", (event, ctx) => {
		const reading = parse(event.headers);
		if (!reading) return;
		last = reading; usageState.reading = reading;
		ctx.ui.setStatus("usage", short(reading));
		try { mkdirSync(dirname(STORE), { recursive: true }); writeFileSync(STORE, JSON.stringify(reading)); } catch { /* display-only cache */ }
	});

	// Overlay window; reads `last` on every render, never touches the network.
	const show = async (ctx: ExtensionContext) => {
		if (!ctx.hasUI) return;
		await ctx.ui.custom<void>((_tui, theme, _kb, done) => new UsagePanel(() => last, (role, text) => theme.fg(role, text), () => done()), {
			overlay: true,
			overlayOptions: { anchor: "center", width: 60, maxHeight: "80%", margin: 1 },
		});
	};

	pi.registerCommand("usage", { description: "Show Claude subscription usage (5h / 7d)", handler: async (_args, ctx) => show(ctx) });
	pi.registerShortcut("alt+u", { description: "Show usage", handler: async (ctx) => show(ctx) });
}
