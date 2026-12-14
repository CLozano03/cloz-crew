/** `/skill:name` anywhere in a prompt, several per prompt. pi only expands one at the very start, so every other case is
 *  rewritten here: the skill bodies go first, the user text stays as typed. */
import { readFileSync } from "node:fs";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const TOKEN = /(?<=^|\s)\/skill:([^\s]+)/g;

export default function skillInline(pi: ExtensionAPI) {
	pi.on("input", (event) => {
		if (event.source === "extension") return { action: "continue" as const };
		const known = new Map(pi.getCommands().filter((c) => c.source === "skill").map((c) => [c.name.slice(6), c.sourceInfo.path]));
		const names = [...new Set([...event.text.matchAll(TOKEN)].map((m) => m[1]!).filter((n) => known.has(n)))];
		// pi handles exactly one skill at position 0 by itself.
		if (names.length === 0 || (names.length === 1 && event.text.startsWith(`/skill:${names[0]}`))) return { action: "continue" as const };
		const blocks: string[] = [];
		for (const n of names) {
			try {
				const body = readFileSync(known.get(n)!, "utf-8").replace(/^---\n[\s\S]*?\n---\n?/, "").trim();
				blocks.push(`<skill name="${n}" location="${known.get(n)}">\n${body}\n</skill>`);
			} catch { /* unreadable skill: leave the token as plain text */ }
		}
		if (!blocks.length) return { action: "continue" as const };
		return { action: "transform" as const, text: `${blocks.join("\n\n")}\n\n${event.text}`, images: event.images };
	});
}
