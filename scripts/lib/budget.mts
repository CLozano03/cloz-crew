// cloz-budget (usage in ../budget.sh). The config file is shell, so budget.sh reads it and passes the values in the environment.
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

class Exit extends Error {
	code: number;
	constructor(message: string, code: number) { super(message); this.code = code; }
}

const env = process.env;
/** A config value that is not a number stops the command: comparing with it could turn a block into a pass. */
function num(name: string): number {
	const text = (env[name] ?? "").trim(), n = Number(text);
	if (!text || !Number.isFinite(n)) throw new Exit(`budget: ${name} is not a number: '${env[name] ?? ""}' (~/.config/cloz/budget.conf)`, 2);
	return n;
}

/** printf's own rounding, on the number as it was written. */
const fixed = (format: string, value: string) => spawnSync("printf", [format, value], { encoding: "utf8" }).stdout;

type Json = any;
const truthy = (v: Json) => v !== undefined && v !== null && v !== false;
let skipped = 0;

/** Weighted units of the session files under dir touched in the last `minutes`; one entry per message id, the last one wins. */
function units(dir: string, source: "claude" | "pi", since: string, minutes: string): number {
	const w = { haiku: num("W_haiku"), sonnet: num("W_sonnet"), opus: num("W_opus") };
	const k = [num("K_in"), num("K_cache_write"), num("K_cache_read"), num("K_out")];
	const fields = source === "claude"
		? ["input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens"]
		: ["input", "cacheWrite", "cacheRead", "output"];
	if (!existsSync(dir)) return 0; // that tool never ran here
	const found = spawnSync("find", [dir, "-name", "*.jsonl", "-mmin", `-${minutes}`, "-print0"], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"], maxBuffer: Infinity });
	if (found.status !== 0) throw new Exit(`budget: cannot list sessions under ${dir}`, 1);
	const byId = new Map<string, number>();
	const add = (line: string) => {
		const e: Json = JSON.parse(line);
		if (e === null) return;
		if (typeof e !== "object" || Array.isArray(e)) throw new Error("not an entry");
		if (source === "claude" && e.type !== "assistant") return;
		const m = e.message;
		if (truthy(m) && (typeof m !== "object" || Array.isArray(m))) throw new Error("bad message");
		if (source === "pi" && m?.role !== "assistant") return;
		const u = m?.usage;
		if (!truthy(u)) return;
		if (typeof u !== "object") throw new Error("bad usage");
		if (!(typeof e.timestamp === "string" && e.timestamp >= since)) return;
		let total = 0;
		fields.forEach((f, i) => {
			const n = truthy(u[f]) ? u[f] : 0;
			if (typeof n !== "number") throw new Error("bad token count");
			total += n * k[i];
		});
		const model = truthy(m.model) ? m.model : "";
		if (typeof model !== "string") throw new Error("bad model");
		const id = source === "claude" ? m.id : e.id ?? m.responseId ?? e.timestamp;
		byId.set(JSON.stringify(id ?? null), (model.includes("haiku") ? w.haiku : model.includes("opus") ? w.opus : w.sonnet) * total);
	};
	for (const file of found.stdout.split("\0").slice(0, -1)) {
		for (const line of readFileSync(file, "utf8").split("\n")) {
			if (!line.trim()) continue;
			try { add(line); } catch { skipped++; }
		}
	}
	// Summed in id order, so the floor matches to the unit.
	return Math.floor([...byId.keys()].sort().reduce((sum, id) => sum + byId.get(id)!, 0));
}

/** The plan windows as written: live from usage-now.sh, else usage.json if fresh, else unknown. */
function plan(piDir: string): { five: string[]; seven: string; source: string } {
	const live = spawnSync("bash", [join(import.meta.dirname, "..", "usage-now.sh")], { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] });
	if (live.status === 0 && live.stdout.trim()) {
		const data: Json = JSON.parse(live.stdout);
		const raw = (key: string): string => {
			if (!Number.isFinite(Number(data[key] ?? NaN))) throw new Exit(`budget: live usage has no number for ${key}: ${live.stdout.trim()}`, 1);
			// The text as sent ("95.0" stays "95.0").
			return new RegExp(`"${key}":\\s*([-+.\\deE]+)`).exec(live.stdout)?.[1] ?? String(data[key]);
		};
		return { five: [raw("p5h")], seven: raw("p7d"), source: "live" };
	}
	const maxAge = num("USAGE_MAX_AGE_MIN");
	let windows: Json[] = [];
	try {
		const data: Json = JSON.parse(readFileSync(join(piDir, "usage.json"), "utf8"));
		if ((Date.now() - (data.at ?? 0)) / 60000 <= maxAge) windows = Object.values(data.windows ?? {});
	} catch { /* no reading: unknown */ }
	const five = windows.filter((w) => /hour/.test(w?.label)).map((w) => {
		if (!Number.isFinite(Number(w.percent ?? NaN))) throw new Exit(`budget: usage.json has no number for '${w.label}'`, 1);
		return String(w.percent);
	});
	return { five, seven: "", source: "cached" };
}

function main([since, minutes, piDir, ...args]: string[]): void {
	const limit = env.LIMIT === "0" ? 0 : num("LIMIT");
	const blockPct = num("BLOCK_PCT"), blockPct7 = num("BLOCK_PCT_7D");
	const claude = units(join(homedir(), ".claude/projects"), "claude", since, minutes);
	const pi = units(join(piDir, "sessions"), "pi", since, minutes);
	const used = claude + pi;
	const { five, seven, source } = plan(piDir);
	let line = `used=${used} units/${env.WINDOW_HOURS}h (claude=${claude} pi=${pi})`;
	line += five.length
		? ` · plan 5h=${five.map((v) => fixed("%.1f", v)).join("")}%${seven && ` 7d=${fixed("%.1f", seven)}%`} (${source})`
		: " · plan unknown";
	const block: string[] = [];
	if (env.LIMIT !== "0") {
		if (limit === 0) throw new Exit("budget: LIMIT must be 0 (off) or a non-zero number", 2);
		line += ` · ${fixed("%.0f", String((100 * used) / limit))}% of LIMIT=${env.LIMIT}`;
		if (used >= num("BLOCK_AT") * limit) block.push(`units >= ${env.BLOCK_AT} of LIMIT`);
	} else line += " · LIMIT off";
	const worst = five.find((v) => Number(v) >= blockPct);
	if (worst !== undefined) block.push(`plan 5h ${worst}% >= ${env.BLOCK_PCT}%`);
	if (seven && Number(seven) >= blockPct7) block.push(`plan 7d ${seven}% >= ${env.BLOCK_PCT_7D}%`);
	console.log(line);
	// Before the block line: callers keep the last line of stderr as the reason.
	if (skipped) console.error(`warning: ${skipped} unreadable session line(s) skipped; their usage is not counted`);
	if (args[0] === "--check" && block.length) throw new Exit(`BUDGET BLOCK: ${block.join("; ")}. Use cloz-spawn --force to override.`, 3);
}

process.stdout.on("error", () => process.exit()); // a reader like `head -1` may close the pipe early
try { main(process.argv.slice(2)); }
catch (e) {
	console.error((e as Error).message);
	process.exitCode = e instanceof Exit ? e.code : 1;
}
