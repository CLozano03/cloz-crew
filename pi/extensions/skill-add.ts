import { existsSync, readdirSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

// /skill-add <name>: load a skill mid-session (clozpi starts with the core list only, see pi/config/skills-core.txt).
// The set lives in an env var because /reload rebuilds extension state but not the process.
const dirs = () => (process.env.CLOZPI_EXTRA_SKILLS ?? "").split(",").filter(Boolean);

export default function (pi: ExtensionAPI) {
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
