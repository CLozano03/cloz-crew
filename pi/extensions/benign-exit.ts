import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { exitCodeOf, isBenignExit } from "../lib/benign-exit.ts";

// diff, grep, test... exit 1 to answer, not to fail: don't paint those red. Output is left untouched
// (the model still sees "Command exited with code 1"); only the error flag is cleared.
export default function benignExit(pi: ExtensionAPI): void {
	pi.on("tool_result", async (event) => {
		if (event.toolName !== "bash" || !event.isError) return undefined;
		const command = (event.input as { command?: unknown }).command;
		if (typeof command !== "string") return undefined;
		const text = event.content.map((c) => (c.type === "text" ? c.text : "")).join("");
		return isBenignExit(command, exitCodeOf(text)) ? { isError: false } : undefined;
	});
}
