import { execFile } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { UsagePanel, type Reading, type RefreshState } from "../lib/usage-panel.ts";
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

// Live reading for the panel: the same script cloz-spawn's budget gate uses (one number everywhere, one cache). It has latency,
// so it never runs on its own: only on `r`, or when the panel opens with a reading older than STALE_MS. The panel shows the last
// reading at once and updates when the call returns.
const STALE_MS = 5 * 60_000;
const SCRIPT = fileURLToPath(new URL("../../scripts/usage-now.sh", import.meta.url));
function fetchLive(maxAgeS: number): Promise<Reading | undefined> {
	const [cmd, args] = existsSync(SCRIPT) ? ["bash", [SCRIPT, String(maxAgeS)]] as const : ["cloz-usage-now", [String(maxAgeS)]] as const;
	return new Promise((resolve) => execFile(cmd, [...args], { timeout: 15_000 }, (err, out) => {
		if (err) return resolve(undefined);
		try {
			const j = JSON.parse(out.trim());
			const windows: Reading["windows"] = [];
			for (const [p, r, label] of [["p5h", "r5h", "5 hours"], ["p7d", "r7d", "7 days"]] as const) {
				if (typeof j[p] !== "number") continue;
				const reset = Date.parse(j[r] ?? "");
				windows.push({ label, percent: j[p], resetAt: Number.isFinite(reset) ? reset : undefined });
			}
			resolve(windows.length ? { at: Date.now(), status: "allowed", windows } : undefined);
		} catch { resolve(undefined); }
	}));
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
		await ctx.ui.custom<void>((tui, theme, _kb, done) => {
			let state: RefreshState = "idle"; let open = true;
			const refresh = (force: boolean) => {
				if (state === "refreshing") return;
				state = "refreshing"; tui.requestRender();
				void fetchLive(force ? 0 : 60).then((r) => {
					if (r) {
						last = r; usageState.reading = r; ctx.ui.setStatus("usage", short(r)); state = "idle";
						try { mkdirSync(dirname(STORE), { recursive: true }); writeFileSync(STORE, JSON.stringify(r)); } catch { /* display-only cache */ }
					} else state = "failed";
					if (open) tui.requestRender();
				});
			};
			if (!last || Date.now() - last.at > STALE_MS) refresh(false);
			return new UsagePanel(() => last, (role, text) => theme.fg(role, text), () => { open = false; done(); }, Date.now,
				{ refresh: () => refresh(true), state: () => state });
		}, {
			overlay: true,
			overlayOptions: { anchor: "center", width: 60, maxHeight: "80%", margin: 1 },
		});
	};

	pi.registerCommand("usage", { description: "Show Claude subscription usage (5h / 7d); r refreshes live", handler: async (_args, ctx) => show(ctx) });
	pi.registerShortcut("alt+u", { description: "Show usage", handler: async (ctx) => show(ctx) });
}
