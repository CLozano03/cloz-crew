import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { VimPromptEditor } from "../lib/vim-prompt-editor.ts";

// Vim modal editing for the prompt. Unaudited pi versions fall back to plain editing with a notice.
export default function vimEditor(pi: ExtensionAPI): void {
	pi.on("session_start", (_event, ctx) => {
		if (!ctx.hasUI) return;
		ctx.ui.setEditorComponent((tui, theme, kb) => new VimPromptEditor(tui, theme, kb, (m) => ctx.ui.notify(m, "warning"), (role, text) => ctx.ui.theme.fg(role, text)));
	});
}
