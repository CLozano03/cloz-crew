import { existsSync, readdirSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { Type } from "typebox";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

// /skill-add <name>: load a skill mid-session (clozpi starts with the core list only, see pi/config/skills-core.txt).
// The set lives in an env var because /reload rebuilds extension state but not the process.
const dirs = () => (process.env.CLOZPI_EXTRA_SKILLS ?? "").split(",").filter(Boolean);

const ROOT = join(homedir(), ".agents", "skills");
const CORE = join(dirname(fileURLToPath(import.meta.url)), "..", "config", "skills-core.txt");

// Skills not in the prompt (clozpi -ns): names only, so the model knows they exist without paying for their descriptions.
const hidden = (): string[] => {
	const core = new Set(readFileSync(CORE, "utf8").split("\n").filter((l) => l && !l.startsWith("#")));
	return readdirSync(ROOT).filter((n) => !n.startsWith("_") && !core.has(n) && existsSync(join(ROOT, n, "SKILL.md")));
};

export default function (pi: ExtensionAPI) {
	if (process.argv.includes("-ns")) {
		const names = hidden();
		pi.registerTool({
			name: "skill_load",
			label: "Load skill",
			description: `Read the instructions of a skill that is not in your skill list. Call it when the task matches one by name, then follow it. Available: ${names.join(", ")}`,
			promptSnippet: "skill_load: read a hidden skill's SKILL.md by name",
			parameters: Type.Object({ name: Type.String() }),
			async execute(_id, p) {
				const ok = names.includes(p.name);
				const text = ok ? readFileSync(join(ROOT, p.name, "SKILL.md"), "utf8") : `unknown skill '${p.name}'. Available: ${names.join(", ")}`;
				return { content: [{ type: "text", text }], details: {} };
			},
		});
	}
	pi.on("resources_discover", async () => ({ skillPaths: dirs() }));
	pi.registerCommand("skill-add", {
		description: "Load an extra skill from ~/.agents/skills now (e.g. /skill-add impeccable)",
		getArgumentCompletions: (prefix: string) => {
			const root = join(homedir(), ".agents", "skills");
			const items = readdirSync(root)
				.filter((n) => !n.startsWith("_") && n.startsWith(prefix) && existsSync(join(root, n, "SKILL.md")))
				.map((n) => ({ value: n, label: n }));
			return items.length ? items : null;
		},
		handler: async (args, ctx) => {
			const name = args.trim();
			const d = join(homedir(), ".agents", "skills", name);
			if (!name || !existsSync(join(d, "SKILL.md"))) return ctx.ui.notify(`skill '${name}' not found in ~/.agents/skills`, "error");
			process.env.CLOZPI_EXTRA_SKILLS = [...new Set([...dirs(), d])].join(",");
			await ctx.reload();
		},
	});
}
