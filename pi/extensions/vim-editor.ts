import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import type { TUI } from "@earendil-works/pi-tui";
import { agentState } from "../lib/agent-state.ts";
import { VimPromptEditor } from "../lib/vim-prompt-editor.ts";

// Vim modal editing for the prompt. Unaudited pi versions fall back to plain editing with a notice.
// The rule title follows the agent lifecycle (agent_start -> working, agent_settled -> idle); event-driven, no timers.
export default function vimEditor(pi: ExtensionAPI): void {
	let tui: TUI | undefined;
	const setWorking = (working: boolean) => {
		if (agentState.working === working) return;
		agentState.working = working;
		tui?.requestRender();
	};
	pi.on("agent_start", () => setWorking(true));
	pi.on("agent_settled", () => setWorking(false));
	pi.on("session_start", (_event, ctx) => {
		if (!ctx.hasUI) return;
		agentState.working = !ctx.isIdle();
		ctx.ui.setEditorComponent((t, theme, kb) => {
			tui = t;
			return new VimPromptEditor(t, theme, kb, (m) => ctx.ui.notify(m, "warning"), (role, text) => ctx.ui.theme.fg(role, text));
		});
	});
}
