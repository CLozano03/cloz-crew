/** `/customize`: pick the palette (lib/customize.ts). */
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { type ExtensionAPI, getAgentDir } from "@earendil-works/pi-coding-agent";
import { CustomizePanel, saveTheme, setHerdrTheme } from "../lib/customize.ts";

// ui.theme is a proxy that setTheme does not accept; this is the instance behind it.
const THEME = Symbol.for("@earendil-works/pi-coding-agent:theme");

export default function customizeExtension(pi: ExtensionAPI) {
	pi.registerCommand("customize", {
		description: "Choose the colour palette (pi and herdr)",
		handler: async (_args, ctx) => {
			if (ctx.mode !== "tui") return;
			const { ui } = ctx;
			const before = (globalThis as any)[THEME];
			const settings = join(getAgentDir(), "settings.json");
			let previewed = false;
			// an instance, not a name: setTheme by name saves it
			const preview = (name: string) => {
				const theme = ui.getTheme(name);
				if (theme) previewed = ui.setTheme(theme).success;
			};
			const picked = await ui.custom<string | undefined>(
				(tui, _theme, _keys, done) => {
					const panel = new CustomizePanel(before?.name, (name) => ui.getTheme(name), preview, done);
					return { render: (w) => panel.render(w), invalidate() {}, handleInput: (data) => { panel.handleInput(data); tui.requestRender(); } };
				},
				{ overlay: true, overlayOptions: { anchor: "center", width: 44, margin: 1 } },
			);
			if (!picked) {
				if (!previewed) return;
				let saved: unknown;
				try { saved = JSON.parse(readFileSync(settings, "utf8")).theme; } catch { /* nothing saved */ }
				// By name pi also resumes following the terminal; it only writes nothing if that name is already saved.
				ui.setTheme(saved === before.name ? before.name : before);
				return;
			}
			try {
				saveTheme(settings, picked);
			} catch (error: any) {
				preview(picked);
				ui.notify(`Paleta aplicada solo a esta sesión: no se pudo guardar settings.json (${error.message})`, "warning");
				return;
			}
			ui.setTheme(picked);
			const notice = await setHerdrTheme(picked);
			if (notice) ui.notify(notice, "warning");
		},
	});
}
