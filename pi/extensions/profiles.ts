import { existsSync, mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { SelectList } from "@earendil-works/pi-tui";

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
// "/" starts a substring filter inside the list (Esc clears it, Enter picks, Backspace edits).
async function pickModel(ctx: ExtensionContext): Promise<string | undefined> {
	const scoped = ctx.scopedModels.map((s) => s.model);
	// provider/id, not bare id: the same id exists under anthropic and openrouter and the bare one may resolve to the wrong provider.
	const ids = [...new Set((scoped.length ? scoped : ctx.modelRegistry.getAvailable()).map((m) => `${m.provider}/${m.id}`))].sort();
	const all = [DEFAULT_MODEL, ...ids, OTHER];
	return ctx.ui.custom<string | undefined>((tui, theme, kb, done) => {
		let q = "", typing = false;
		const mk = () => {
			const items = all.filter((i) => i === DEFAULT_MODEL || i === OTHER || i.toLowerCase().includes(q.toLowerCase())).map((v) => ({ value: v, label: v }));
			const l = new SelectList(items, 12, {
				selectedPrefix: (t) => theme.fg("accent", t), selectedText: (t) => theme.fg("accent", t),
				description: (t) => theme.fg("muted", t), scrollInfo: (t) => theme.fg("dim", t), noMatch: (t) => theme.fg("warning", t),
			});
			l.onSelect = (it) => done(it.value === DEFAULT_MODEL ? "" : it.value);
			l.onCancel = () => done(undefined);
			return l;
		};
		let list = mk();
		return {
			render: (w: number) => [
				theme.fg("accent", theme.bold("MODEL")) + (typing || q ? theme.fg("muted", `  /${q}${typing ? "▏" : ""}`) : ""),
				...list.render(w),
				theme.fg("dim", typing ? "type to filter • enter select • esc clear" : "↑↓ navigate • / search • enter select • esc cancel"),
			],
			handleInput(d: string) {
				if (typing) {
					if (kb.matches(d, "tui.select.cancel")) { typing = false; q = ""; list = mk(); }
					else if (kb.matches(d, "tui.select.confirm") || kb.matches(d, "tui.select.up") || kb.matches(d, "tui.select.down")) { typing = false; list.handleInput(d); }
					else if (d === "\x7f" || d === "\b") { q = q.slice(0, -1); list = mk(); }
					else if (d.length === 1 && d >= " ") { q += d; list = mk(); }
				} else if (d === "/") typing = true;
				else list.handleInput(d);
				tui.requestRender();
			},
			invalidate: () => list.invalidate(),
		};
	});
}
const label = (n: string) => { const p = load(n); return `${n.padEnd(12)} [${source(n)}]  ${(p.MODEL || "default").padEnd(20)} ${p.DESCRIPTION}`; };

async function edit(ctx: ExtensionContext, n: string): Promise<void> {
	for (;;) {
		const p = load(n);
		const rows = FIELDS.map((k) => `${k.padEnd(12)} ${p[k] || "(empty)"}`);
		const pick = await ctx.ui.select(`Edit ${n} (saved to ${USER})`, [...rows, "Done"]);
		if (!pick || pick === "Done") return;
		const key = FIELDS[rows.indexOf(pick)]!;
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

async function manage(ctx: ExtensionContext): Promise<void> {
	if (!ctx.hasUI) return;
	const NEW = "+ New profile";
	for (;;) {
		const list = all();
		const pick = await ctx.ui.select("Worker profiles", [...list.map(label), NEW]);
		if (!pick) return;
		if (pick === NEW) {
			const name = (await ctx.ui.input("New profile name", "e.g. docs"))?.trim();
			if (!name || !/^[\w-]+$/.test(name)) { if (name) ctx.ui.notify("Use letters, numbers, - or _", "warning"); continue; }
			if (all().includes(name)) { ctx.ui.notify(`${name} already exists`, "warning"); continue; }
			const from = await ctx.ui.select("Copy settings from", list);
			save(name, from ? load(from) : { ...DEFAULTS });
			await edit(ctx, name);
			continue;
		}
		const n = list.find((x) => label(x) === pick);
		if (!n) continue;
		const actions = ["Edit", ...(source(n) === "user" ? [names(REPO).includes(n) ? "Reset to default" : "Delete"] : []), "Back"];
		const act = await ctx.ui.select(`${n} (${source(n)})`, actions);
		if (act === "Edit") await edit(ctx, n);
		else if (act === "Reset to default" || act === "Delete") {
			if (await ctx.ui.confirm(act, `Remove ${join(USER, `${n}.conf`)}?`)) { rmSync(join(USER, `${n}.conf`)); ctx.ui.notify(`${n}: ${act.toLowerCase()} done`, "info"); }
		}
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
