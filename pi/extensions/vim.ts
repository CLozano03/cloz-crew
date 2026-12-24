/**
 * Vim prompt editor (@jadelclemens/pi-vim) with the cloz prompt chrome. pi has a single editor slot
 * (ctx.ui.setEditorComponent), so this extension owns it; pi-vim stays installed under ~/.pi/agent/npm but is NOT
 * listed in settings.json "packages" (install.sh handles that). Type-ahead uses pi's built-in queue (Enter steers,
 * Ctrl+Q follow-up (Alt+Enter is taken by WezTerm fullscreen)); pi-steer-queue was dropped once worker results became non-blocking (crew-inbox.ts).
 */
import { homedir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { agentState } from "../lib/agent-state.ts";
import { loadPrefs, prefs } from "../lib/prefs.ts";
import { canFrame, framePrompt, PROMPT_INDENT } from "../lib/prompt-chrome.ts";

const NM = join(process.env.PI_CODING_AGENT_DIR ?? join(homedir(), ".pi", "agent"), "npm", "node_modules");
const load = (rel: string) => import(pathToFileURL(join(NM, rel)).href);

export default async function vimEditor(pi: ExtensionAPI) {
	loadPrefs();
	let vim: any, config: any, search: any;
	try {
		[vim, config, search] = await Promise.all([
			load("@jadelclemens/pi-vim/vim-editor.ts"),
			load("@jadelclemens/pi-vim/config.ts"),
			load("@jadelclemens/pi-vim/search.ts"),
		]);
	} catch (e) {
		console.error("[vim] pi-vim not installed; run install.sh", e);
		return;
	}

	let ctx: ExtensionContext | undefined;
	const MODE_LABEL: Record<string, string> = { normal: "NORMAL", insert: "INSERT", replace: "REPLACE", visual: "VISUAL", "visual-line": "VISUAL LINE" };

	const plainInput = Object.getPrototypeOf(vim.VimEditor.prototype).handleInput; // pi's own editor, for Vim off
	class ClozVimEditor extends vim.VimEditor {
		/** pi's handler, without the /settings rename. */
		declare submit?: (text: string) => void;
		private modeLabel(): string | undefined {
			if (!prefs.vim) return undefined;
			const m = this.vimState.mode as string;
			if (m === "command-line" && search.getSearchState().active) return search.getSearchPrompt() + "█";
			return MODE_LABEL[m] ?? (m === "operator-pending" ? "NORMAL" : undefined);
		}

		/** Every `/skill:<known skill>` token is painted purple (no theme role is purple, so raw 256-color). */
		private paintSkill(lines: string[]) {
			const known = new Set(pi.getCommands().filter((c) => c.source === "skill").map((c) => c.name));
			for (let i = 1; i < lines.length; i++) {
				lines[i] = lines[i]!.replace(/(?<=^|\s|\x1b\[[0-9;]*m)\/(skill:[^\s\x1b]+)/g, (t, n) => (known.has(n) ? `\x1b[38;5;141m${t}\x1b[39m` : t));
			}
		}

		/** `› ` arrow + titled top rule with the vim mode inside it (prompt-chrome.ts). pi-vim's own label is disabled. */
		render(width: number): string[] {
			if (!canFrame(width)) return super.render(width);
			const lines = super.render(width - PROMPT_INDENT);
			this.paintSkill(lines);
			const menu = (this as any).renderedAutocompleteHeight ?? 0;
			const fg = (role: any, text: string) => this.cx().ui.theme.fg(role, text);
			return framePrompt(lines, width, { border: (this as any).borderColor, fg, mode: this.modeLabel(), working: agentState.working, autocompleteHeight: menu });
		}

		/** A paste (voice dictation, clipboard) always lands as text, so it leaves you typing in INSERT. */
		handleInput(data: string) {
			if (data.startsWith("\x1b[200~") && this.vimState.mode !== "insert") this.vimState.mode = "insert";
			if (prefs.vim) return super.handleInput(data);
			this.vimState.mode = "insert"; // may have been turned off from NORMAL
			plainInput.call(this, data);
		}

		handleMouse(event: any) {
			return super.handleMouse({ ...event, x: event.x - PROMPT_INDENT, width: Math.max(1, event.width - PROMPT_INDENT) });
		}

		constructor(tui: any, theme: any, private readonly kb: any, private readonly cx: () => ExtensionContext, cfg: any) {
			super(tui, theme, kb, undefined, undefined, cfg);
			// pi runs its own /settings before any extension command, so it is renamed on the way in. An accessor, because pi assigns onSubmit later.
			Object.defineProperty(this, "onSubmit", {
				configurable: true,
				get: () => this.submit && ((text: string) => this.submit!(text.trim() === "/settings" ? "/customize" : text)),
				set: (submit) => { this.submit = submit; },
			});
		}
	}

	let editor: any;
	let tui: any;
	const setWorking = (working: boolean) => {
		if (agentState.working === working) return;
		agentState.working = working;
		tui?.requestRender();
	};
	pi.on("agent_start", () => setWorking(true));
	pi.on("agent_settled", () => setWorking(false));

	pi.on("session_start", (_event, sessionCtx) => {
		ctx = sessionCtx;
		if (sessionCtx.mode !== "tui") return;
		agentState.working = !sessionCtx.isIdle();
		const cfg = { ...config.loadConfig(sessionCtx.cwd), disableModeIndicator: true };
		sessionCtx.ui.setEditorComponent((t: any, theme: any, kb: any) => {
			tui = t;
			editor = new ClozVimEditor(t, theme, kb, () => ctx ?? sessionCtx, cfg);
			return editor;
		});
	});

	// /customize opens pi's own menus through here.
	pi.events.on("cloz:submit", (data) => {
		const e = data as { text: string; sent?: boolean };
		if (!editor?.submit) return;
		e.sent = true;
		editor.submit(e.text);
	});

	pi.on("session_shutdown", () => {
		editor?.dispose?.();
		editor = undefined;
		ctx = undefined;
	});
}
