import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

/** A cloz limit: env var, else `key=` in ~/.config/cloz/budget.conf, else the default; 0 = off. */
export function clozLimit(env: string, key: string, fallback: number): number {
	if (process.env[env]) return Number(process.env[env]) || 0;
	try {
		const m = new RegExp(`^${key}=["']?(\\d+)`, "m").exec(readFileSync(join(homedir(), ".config", "cloz", "budget.conf"), "utf8"));
		if (m) return Number(m[1]);
	} catch {
		// no config: default
	}
	return fallback;
}
