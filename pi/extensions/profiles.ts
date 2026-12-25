import { existsSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { filterList } from "../lib/filter-list.ts";

// /profiles: browse and edit worker profiles (same files as `cloz-profiles`, see scripts/profiles.sh).
// Defaults live in <repo>/profiles; edits are always written to the user dir, which wins on same name.
const REPO = join(dirname(fileURLToPath(import.meta.url)), "..", "..", "profiles");
const USER = process.env.CLOZ_PROFILES_DIR ?? join(homedir(), ".config", "cloz", "profiles");

type Profile = Record<string, string>;
const FIELDS = ["DESCRIPTION", "KIND", "MODEL", "TOOLS", "MCP", "EXTENSIONS", "CONTEXT", "SKILLS"] as const;
const DEFAULTS: Profile = { DESCRIPTION: "", KIND: "pi", MODEL: "", TOOLS: "", MCP: "1", EXTENSIONS: "1", CONTEXT: "1", SKILLS: "" };
const CHOICES: Record<string, string[]> = { KIND: ["pi", "claude"], MCP: ["0", "1"], EXTENSIONS: ["0", "1"], CONTEXT: ["0", "1"] };
const HELP: Record<string, string> = {
	DESCRIPTION: "Short description", KIND: "Agent runtime", MODEL: "Model id (empty = default)",
	TOOLS: "Allowed tools, comma separated (empty = all)", MCP: "Load MCP servers? (0 = no)",
	EXTENSIONS: "Load extensions? (0 = no)", CONTEXT: "Load AGENTS.md/CLAUDE.md? (0 = no)", SKILLS: "Extra skills always loaded (space separated names)",
};

const parse = (text: string): Profile => {
	const p: Profile = { ...DEFAULTS };
	for (const line of text.split("\n")) {
		const m = /^([A-Z_]+)=(.*)$/.exec(line.trim());
		if (m) p[m[1]!] = m[2]!.replace(/^(["'])(.*)\1$/, "$2");
	}
	return p;
};
const serialize = (p: Profile) => FIELDS.map((k) => `${k}=${/[\s"'$]/.test(p[k] ?? "") ? `"${(p[k] ?? "").replace(/"/g, "'")}"` : (p[k] ?? "")}`).join("\n") + "\n";
const names = (dir: string) => (existsSync(dir) ? readdirSync(dir).filter((f) => f.endsWith(".conf")).map((f) => f.slice(0, -5)) : []);
const source = (n: string) => (existsSync(join(USER, `${n}.conf`)) ? "user" : "repo");
const load = (n: string): Profile => parse(readFileSync(join(source(n) === "user" ? USER : REPO, `${n}.conf`), "utf8"));
const all = () => [...new Set([...names(USER), ...names(REPO)])].sort();
const save = (n: string, p: Profile) => { mkdirSync(USER, { recursive: true }); writeFileSync(join(USER, `${n}.conf`), serialize(p)); };
const OTHER = "Other (type it)";
const DEFAULT_MODEL = "(default)";
async function pickModel(ctx: ExtensionContext): Promise<string | undefined> {
	const scoped = ctx.scopedModels.map((s) => s.model);
	// provider/id, not bare id: the same id exists under anthropic and openrouter and the bare one may resolve to the wrong provider.
	const ids = [...new Set((scoped.length ? scoped : ctx.modelRegistry.getAvailable()).map((m) => `${m.provider}/${m.id}`))].sort();
	const all = [DEFAULT_MODEL, ...ids, OTHER];
	return ctx.ui.custom<string | undefined>((tui, theme, kb, done) => {
		const list = filterList("MODEL", all, theme, kb, (v) => done(v === DEFAULT_MODEL ? "" : v), { always: [DEFAULT_MODEL, OTHER] });
		return { ...list, handleInput: (d: string) => { list.handleInput!(d); tui.requestRender(); } };
	});
}
const label = (n: string) => { const p = load(n); return `${n.padEnd(12)} [${source(n)}]  ${(p.MODEL || "default").padEnd(20)} ${p.DESCRIPTION}`; };

async function edit(ctx: ExtensionContext, n: string): Promise<void> {
	let last = 0;
	for (;;) {
		const p = load(n);
		const rows = FIELDS.map((k) => `${k.padEnd(12)} ${p[k] || "(empty)"}`);
		const pick = await ctx.ui.select(`Edit ${n} (saved to ${USER})`, [...rows, "Done"], { start: rows[last] } as object); // `start`: only the /customize window uses it
		if (!pick || pick === "Done") return;
		last = rows.indexOf(pick);
		const key = FIELDS[last]!;
		let value = CHOICES[key]
			? await ctx.ui.select(`${key}: ${HELP[key]}`, CHOICES[key]!)
			: key === "MODEL" && p.KIND === "pi"
				? await pickModel(ctx)
				: await ctx.ui.input(`${key}: ${HELP[key]}`, p[key] || "");
		if (value === OTHER) value = await ctx.ui.input(`${key}: ${HELP[key]}`, p[key] || "");
		if (value === undefined) continue;
		save(n, { ...p, [key]: value.trim() });
		ctx.ui.notify(`${n}: ${key}=${value.trim() || "(empty)"}`, "info");
	}
}

export const profileRows = () => all().map((name) => ({ name, model: load(name).MODEL || "default", source: source(name), description: load(name).DESCRIPTION! }));

export async function createProfile(ctx: ExtensionContext): Promise<void> {
	const name = (await ctx.ui.input("New profile name (e.g. docs)"))?.trim();
	if (!name || !/^[\w-]+$/.test(name)) { if (name) ctx.ui.notify("Use letters, numbers, - or _", "warning"); return; }
	if (all().includes(name)) return ctx.ui.notify(`${name} already exists`, "warning");
	const from = await ctx.ui.select("Copy settings from", all());
	save(name, from ? load(from) : { ...DEFAULTS });
	await edit(ctx, name);
}

export async function openProfile(ctx: ExtensionContext, n: string): Promise<void> {
	if (source(n) === "repo") return edit(ctx, n); // nothing to reset or delete
	const act = await ctx.ui.select(`${n} (user)`, ["Edit", names(REPO).includes(n) ? "Reset to default" : "Delete", "Back"]);
	if (act === "Edit") await edit(ctx, n);
	else if (act === "Reset to default" || act === "Delete") {
		if (await ctx.ui.confirm(act, `Remove ${join(USER, `${n}.conf`)}?`)) { rmSync(join(USER, `${n}.conf`)); ctx.ui.notify(`${n}: ${act.toLowerCase()} done`, "info"); }
	}
}

async function manage(ctx: ExtensionContext): Promise<void> {
	if (!ctx.hasUI) return;
	const NEW = "+ New profile";
	for (;;) {
		const list = all();
		const pick = await ctx.ui.select("Worker profiles", [...list.map(label), NEW]);
		if (!pick) return;
		const n = list.find((x) => label(x) === pick);
		await (n ? openProfile(ctx, n) : createProfile(ctx));
	}
}

export default function profiles(pi: ExtensionAPI): void {
	// Running the orchestrate skill in an interactive session switches this session to the `orchestrate` profile's MODEL.
	pi.on("input", async (event, ctx) => {
		if (event.source === "extension" || !/(?<=^|\s)\/(skill:)?cloz-orchestrate\b/.test(event.text) || !all().includes("orchestrate")) return { action: "continue" as const };
		const want = load("orchestrate").MODEL;
		const [prov, ...rest] = want.split("/");
		const m = want && (ctx.modelRegistry.find(prov!, rest.join("/")) ?? (ctx.model && ctx.modelRegistry.find(ctx.model.provider, want)));
		if (m && (m.provider !== ctx.model?.provider || m.id !== ctx.model?.id)) {
			if (await pi.setModel(m)) ctx.ui.notify(`orchestrate profile: model ${m.provider}/${m.id}`, "info");
			else ctx.ui.notify(`orchestrate profile: no auth for ${m.provider}/${m.id}`, "warning");
		} else if (want && !m) ctx.ui.notify(`orchestrate profile: model "${want}" not found, keeping current`, "warning");
		return { action: "continue" as const };
	});
	pi.registerCommand("profiles", { description: "Browse and edit worker profiles (model, tools, skills, MCP)", handler: async (_a, ctx) => manage(ctx) });
}
