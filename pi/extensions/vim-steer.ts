/**
 * Vim prompt editor + steer queue in ONE editor component.
 *
 * pi has a single editor slot (ctx.ui.setEditorComponent), so @jadelclemens/pi-vim and pi-steer-queue overwrite each
 * other when both are registered as packages. This extension owns the slot: it extends pi-vim's VimEditor and puts
 * pi-steer-queue's key routing in front of it. Both packages stay installed under ~/.cloz-pi/agent/npm but are NOT
 * listed in settings.json "packages" (install.sh handles that).
 *
 * Conflict rules: Esc while editing a queued item cancels the edit only in vim normal mode (in insert mode Esc first
 * returns to normal, as vim users expect). Everything else is steer-queue's routing, unchanged.
 */
import { homedir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { matchesKey } from "@earendil-works/pi-tui";
import { agentState } from "../lib/agent-state.ts";
import { canFrame, framePrompt, PROMPT_INDENT } from "../lib/prompt-chrome.ts";

const NM = join(process.env.PI_CODING_AGENT_DIR ?? join(homedir(), ".cloz-pi", "agent"), "npm", "node_modules");
const load = (rel: string) => import(pathToFileURL(join(NM, rel)).href);

const WIDGET = "steer-queue";

export default async function vimSteer(pi: ExtensionAPI) {
	let vim: any, config: any, steer: any, render: any, search: any;
	try {
		[vim, config, steer, render, search] = await Promise.all([
			load("@jadelclemens/pi-vim/vim-editor.ts"),
			load("@jadelclemens/pi-vim/config.ts"),
			load("pi-steer-queue/src/extension.ts"),
			load("pi-steer-queue/src/render.ts"),
			load("@jadelclemens/pi-vim/search.ts"),
		]);
	} catch (e) {
		console.error("[vim-steer] pi-vim / pi-steer-queue not installed; run install.sh", e);
		return;
	}

	let ctx: ExtensionContext | undefined;
	const refresh = () => {
		if (!ctx || ctx.mode !== "tui") return;
		const view = queue.view();
		if (!view) return void ctx.ui.setWidget(WIDGET, undefined);
		ctx.ui.setWidget(WIDGET, (_tui: any, theme: any) => ({
			render: (width: number) => {
				const current = queue.view();
				return current ? render.renderQueueBox(current, width, theme) : [];
			},
			invalidate() {},
		}));
	};
	const queue = steer.createSteerQueueExtension(pi, refresh);

	const MODE_LABEL: Record<string, string> = { normal: "NORMAL", insert: "INSERT", replace: "REPLACE", visual: "VISUAL", "visual-line": "VISUAL LINE" };

	class VimSteerEditor extends vim.VimEditor {
		private modeLabel(): string | undefined {
			const m = this.vimState.mode as string;
			if (m === "command-line" && search.getSearchState().active) return search.getSearchPrompt() + "█";
			return MODE_LABEL[m] ?? (m === "operator-pending" ? "NORMAL" : undefined);
		}

		/** `› ` arrow + titled top rule with the vim mode inside it (prompt-chrome.ts). pi-vim's own label is disabled. */
		render(width: number): string[] {
			if (!canFrame(width)) return super.render(width);
			const lines = super.render(width - PROMPT_INDENT);
			const menu = (this as any).renderedAutocompleteHeight ?? 0;
			const fg = (role: any, text: string) => this.cx().ui.theme.fg(role, text);
			return framePrompt(lines, width, { border: (this as any).borderColor, fg, mode: this.modeLabel(), working: agentState.working, autocompleteHeight: menu });
		}

		handleMouse(event: any) {
			return super.handleMouse({ ...event, x: event.x - PROMPT_INDENT, width: Math.max(1, event.width - PROMPT_INDENT) });
		}

		constructor(tui: any, theme: any, private readonly kb: any, private readonly cx: () => ExtensionContext, cfg: any) {
			super(tui, theme, kb, undefined, undefined, cfg);
		}

		handleInput(data: string): void {
			const q = queue;
			const kb = this.kb;
			const empty = this.getText().trim() === "";
			const idle = !this.isShowingAutocomplete();

			if (kb.matches(data, "tui.input.submit") && idle) {
				if (q.isEditing()) {
					q.saveEdit(this.getText(), this.cx());
					this.setText("");
					return;
				}
				if (empty && q.hasItems()) {
					this.setText("");
					q.emptyEnter(this.cx());
					return;
				}
			}

			if (q.isEditing() && kb.matches(data, "app.interrupt") && idle && this.isInNormalMode()) {
				q.cancelEdit(this.cx());
				this.setText("");
				return;
			}

			if (matchesKey(data, "up") && (q.isEditing() || (empty && q.hasItems()))) {
				const text = q.selectPrevious();
				if (text !== undefined) return void this.setText(text);
			}

			if (matchesKey(data, "down") && q.isEditing()) {
				const text = q.selectNext();
				if (text !== undefined) this.setText(text);
				return;
			}

			if (kb.matches(data, "app.message.dequeue") && q.hasItems() && !q.isEditing()) {
				const text = q.dequeueAll();
				if (text) return void this.setText([text, this.getText()].filter((t) => t.trim()).join("\n\n"));
			}

			super.handleInput(data);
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
			editor = new VimSteerEditor(t, theme, kb, () => ctx ?? sessionCtx, cfg);
			return editor;
		});
	});

	pi.on("session_shutdown", () => {
		editor?.dispose?.();
		editor = undefined;
		ctx = undefined;
	});
}
