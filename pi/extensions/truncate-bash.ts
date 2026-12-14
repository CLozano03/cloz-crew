/**
 * Caps the output of `bash` tool calls before it enters the model's context (tool output was the biggest consumer).
 * The agent cannot skip it. The full output is saved to a temp file whose path is in the note, so nothing is lost.
 * Limits: CLOZ_TOOL_MAX_LINES (default 200), CLOZ_TOOL_MAX_BYTES (default 20000). Loaded by the orchestrator (pi package) and by workers (profiles.sh).
 */
import { mkdirSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { truncateOutput } from "../lib/truncate-output.ts";

const num = (v: string | undefined, d: number): number => (Number.isFinite(Number(v)) && Number(v) > 0 ? Number(v) : d);

export default function truncateBash(pi: ExtensionAPI): void {
	pi.on("tool_result", async (event) => {
		if (event.toolName !== "bash") return undefined;
		const maxLines = num(process.env.CLOZ_TOOL_MAX_LINES, 200);
		const maxBytes = num(process.env.CLOZ_TOOL_MAX_BYTES, 20000);
		let changed = false;
		const content = event.content.map((part) => {
			if (part.type !== "text") return part;
			let file = "";
			const cap = truncateOutput(part.text, maxLines, maxBytes, (l, b) => {
				if (!file) {
					try {
						const dir = join(tmpdir(), "cloz-tool-output");
						mkdirSync(dir, { recursive: true });
						file = join(dir, `${event.toolCallId.replace(/[^\w-]/g, "_")}.txt`);
						writeFileSync(file, part.text);
					} catch {
						file = "(could not save)";
					}
				}
				return `[cloz: output cut, ${l} lines / ${b} bytes. Full output: ${file}. Next time limit it (| head, | tail, rg -l, --stat) or search that file.]`;
			});
			if (cap.cut) changed = true;
			return cap.cut ? { ...part, text: cap.text } : part;
		});
		return changed ? { content } : undefined;
	});
}
