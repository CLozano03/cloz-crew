// What /customize toggles, shared by the extensions that read it at use time, so a change applies at once.
// Order: environment variable, then the file, then the default.
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { mergeJson } from "./json-file.ts";

const DEFAULTS = { barCost: true, barTokens: true, barUsage: true, barCrew: true, vim: true, modelSwitch: true, toolMaxLines: 200, toolMaxBytes: 20000 };
export type Prefs = typeof DEFAULTS;

// On globalThis: pi loads each extension with its own copy of this module.
export const prefs: Prefs = ((globalThis as any)[Symbol.for("cloz-pi:prefs")] ??= { ...DEFAULTS });
export const prefsFile = () => process.env.CLOZ_PI_PREFS ?? join(homedir(), ".config", "cloz", "pi.json");

const limit = (...values: unknown[]) => values.map(Number).find((n) => Number.isFinite(n) && n > 0)!;

/** Each extension that uses `prefs` calls this when it loads. */
export function loadPrefs(env: NodeJS.ProcessEnv = process.env): void {
	let saved: any;
	try { saved = JSON.parse(readFileSync(prefsFile(), "utf8")); } catch { /* missing or broken: defaults */ }
	const next: any = { ...DEFAULTS };
	for (const key of Object.keys(DEFAULTS)) if (typeof saved?.[key] === "boolean" && typeof next[key] === "boolean") next[key] = saved[key];
	if (env.CLOZ_MODEL_SWITCH) next.modelSwitch = env.CLOZ_MODEL_SWITCH !== "0";
	next.toolMaxLines = limit(env.CLOZ_TOOL_MAX_LINES, saved?.toolMaxLines, DEFAULTS.toolMaxLines);
	next.toolMaxBytes = limit(env.CLOZ_TOOL_MAX_BYTES, saved?.toolMaxBytes, DEFAULTS.toolMaxBytes);
	Object.assign(prefs, next);
}

/** Applies now and saves; if saving throws, it still holds for this session. */
export function setPref<K extends keyof Prefs>(key: K, value: Prefs[K]): void {
	prefs[key] = value;
	mergeJson(prefsFile(), { [key]: value });
}
