import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

// Claude Pro/Max sends per-window utilization (0..1) and reset (unix seconds) on every
// response; there is no usage endpoint. Based on gentle-pi's parseAnthropicHeaders (MIT).
const PREFIX = "anthropic-ratelimit-unified-";
const WINDOWS = [["5h", "5 hours"], ["7d", "7 days"]] as const;
const STORE = join(process.env.PI_CODING_AGENT_DIR ?? join(homedir(), ".pi", "agent"), "usage.json");

interface Reading { at: number; status?: string; windows: { label: string; percent: number; resetAt?: number }[] }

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

function until(ms: number): string {
	const m = Math.max(0, Math.round((ms - Date.now()) / 60000));
	return m >= 1440 ? `${Math.floor(m / 1440)}d ${Math.floor((m % 1440) / 60)}h` : `${Math.floor(m / 60)}h ${m % 60}m`;
}

function render(r: Reading): string {
	const lines = r.windows.map((w) => {
		const filled = Math.min(20, Math.round(w.percent / 5));
		return `${w.label.padEnd(8)} ${"█".repeat(filled)}${"░".repeat(20 - filled)} ${w.percent.toFixed(0).padStart(3)}%` + (w.resetAt ? `  resets in ${until(w.resetAt)}` : "");
	});
	const age = Math.round((Date.now() - r.at) / 60000);
	return [...lines, `${r.status === "rejected" ? "LIMIT REACHED · " : ""}updated ${age}m ago`].join("\n");
}

const short = (r: Reading) => `${r.status === "rejected" ? "LIMIT " : ""}` + r.windows.map((w) => `${w.label.split(" ")[0]![0]}${w.label.includes("hours") ? "h" : "d"} ${w.percent.toFixed(0)}%`).join(" · ");

export default function usage(pi: ExtensionAPI): void {
	let last: Reading | undefined;
	try { last = JSON.parse(readFileSync(STORE, "utf8")) as Reading; } catch { /* no previous reading */ }

	pi.on("session_start", (_e, ctx) => { if (last) ctx.ui.setStatus("usage", short(last)); });

	pi.on("after_provider_response", (event, ctx) => {
		const reading = parse(event.headers);
		if (!reading) return;
		last = reading;
		ctx.ui.setStatus("usage", short(reading));
		try { mkdirSync(dirname(STORE), { recursive: true }); writeFileSync(STORE, JSON.stringify(reading)); } catch { /* display-only cache */ }
	});

	const show = (ctx: { ui: { notify(m: string, t?: "info" | "warning" | "error"): void } }) =>
		ctx.ui.notify(last ? render(last) : "No usage yet: it arrives with the first Anthropic response.", last?.status === "rejected" ? "warning" : "info");

	pi.registerCommand("usage", { description: "Show Claude subscription usage (5h / 7d)", handler: async (_args, ctx) => show(ctx) });
	pi.registerShortcut("alt+u", { description: "Show usage", handler: async (ctx) => show(ctx) });
}
