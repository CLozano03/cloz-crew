/** `/customize` (and `/settings`, see vim.ts): one panel for the harness (lib/customize.ts). */
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { getSupportedThinkingLevels } from "@earendil-works/pi-ai";
import { type ExtensionAPI, type ExtensionCommandContext, getAgentDir } from "@earendil-works/pi-coding-agent";
import { CustomizePanel, PALETTES, type Row, saveTheme, setHerdrTheme } from "../lib/customize.ts";
import { manage } from "./profiles.ts";
import { loadPrefs, prefs, setPref, type Prefs } from "../lib/prefs.ts";

// ui.theme is a proxy that setTheme does not accept; this is the instance behind it.
const THEME = Symbol.for("@earendil-works/pi-coding-agent:theme");
const YES_NO = [{ value: true, label: "Sí" }, { value: false, label: "No" }];

export default function customizeExtension(pi: ExtensionAPI) {
	loadPrefs();

	const panelRows = (ctx: ExtensionCommandContext, palette: Row, dialogs: () => ReturnType<CustomizePanel["dialogs"]>): Row[] => {
		const { ui } = ctx;
		const pref = (category: string, key: keyof Prefs, label: string, hint: string, choices: Row["choices"] = YES_NO): Row => ({
			category, label, hint, choices,
			get: () => prefs[key],
			set: (value) => {
				try { setPref(key, value); } catch (error: any) { ui.notify(`Cambio solo para esta sesión: no se pudo guardar (${error.message})`, "warning"); }
			},
		});
		const open = (category: string, label: string, command: string, hint: string): Row => ({
			category, label, hint, close: true,
			run: () => {
				const e: { text: string; sent?: boolean } = { text: command };
				pi.events.emit("cloz:submit", e);
				if (!e.sent) ui.setEditorText(command); // no Vim editor loaded: Enter runs it
			},
		});
		const pickModel = async () => {
			const scoped = ctx.scopedModels.map((s) => s.model);
			const models = new Map((scoped.length ? scoped : ctx.modelRegistry.getAvailable()).map((m) => [`${m.provider}/${m.id}`, m]));
			const pick = await dialogs().select("Modelo de esta sesión", [...models.keys()].sort(), ctx.model && `${ctx.model.provider}/${ctx.model.id}`);
			if (pick && !(await pi.setModel(models.get(pick)!))) ui.notify(`Sin credenciales para ${pick}`, "warning");
		};
		const inside = (flow: () => Promise<void>) => () => flow().catch((error) => ui.notify(error.message, "error"));
		const limits = (values: number[], unit: string) => values.map((value) => ({ value, label: `${value} ${unit}` }));
		return [
			palette,
			pref("Aspecto", "barCost", "Barra: coste", "Coste de la sesión en la barra de arriba"),
			pref("Aspecto", "barTokens", "Barra: tokens", "Tokens de entrada y salida en la barra"),
			pref("Aspecto", "barUsage", "Barra: uso", "Uso de la suscripción en la barra"),
			pref("Aspecto", "barCrew", "Barra: crew", "Resumen de los workers en la barra"),
			pref("Aspecto", "vim", "Vim", "Modos de Vim en el prompt; con No, escribes sin modos"),
			{ category: "Modelo", get label() { return `Modelo: ${ctx.model?.id ?? "ninguno"}`; }, hint: "Enter elige; solo esta sesión (/model para el habitual)", run: inside(pickModel) },
			{
				category: "Modelo", label: "Thinking", hint: "Solo esta sesión (/thinking para el habitual)",
				get choices() { return (ctx.model ? getSupportedThinkingLevels(ctx.model) : []).map((value) => ({ value, label: value })); },
				get: () => pi.getThinkingLevel(), set: (level) => pi.setThinkingLevel(level),
			},
			open("Modelo", "Modelos de Ctrl+P", "/scoped-models", "Qué modelos recorre Ctrl+P"),
			pref("Modelo", "modelSwitch", "Cambio por fase", "Opus piensa y Sonnet sigue tras DONE; solo dentro de herdr"),
			{
				category: "Workers", label: "Perfiles", hint: "Enter: modelo, tools, skills y MCP de cada worker",
				run: inside(() => manage({ hasUI: true, ui: dialogs(), scopedModels: ctx.scopedModels, modelRegistry: ctx.modelRegistry } as unknown as ExtensionCommandContext)),
			},
			pref("Cloz", "toolMaxLines", "Salida: líneas", "Recorte de bash; los workers lo leen al arrancar", limits([100, 200, 400, 1000], "líneas")),
			pref("Cloz", "toolMaxBytes", "Salida: tamaño", "Recorte de bash; los workers lo leen al arrancar", limits([10000, 20000, 40000, 80000], "bytes")),
			...pi.getCommands().filter((c) => c.source === "extension" && c.name !== "customize").map((c): Row => ({
				category: "Comandos", label: `/${c.name}`, hint: c.description ?? "Enter lo deja escrito en el prompt", close: true,
				run: () => ui.setEditorText(`/${c.name} `),
			})),
			open("Pi…", "Ajustes de pi", "/settings", "El menú original de pi"),
			open("Pi…", "Atajos de teclado", "/hotkeys", "Lista de atajos de pi"),
		];
	};

	pi.registerCommand("customize", {
		description: "Settings panel: look, model, workers, limits, commands and pi's own settings",
		handler: async (_args, ctx) => {
			if (ctx.mode !== "tui") return;
			const { ui } = ctx;
			let before = (globalThis as any)[THEME];
			let shown: string | undefined = before?.name;
			let previewed = false;
			const settings = join(getAgentDir(), "settings.json");
			// an instance, not a name: setTheme by name saves it
			const preview = (name: string) => {
				const theme = ui.getTheme(name);
				if (theme && ui.setTheme(theme).success) { previewed = true; shown = name; }
			};
			const apply = async (name: string) => {
				try {
					saveTheme(settings, name);
				} catch (error: any) {
					preview(name);
					before = ui.getTheme(name); previewed = false;
					ui.notify(`Paleta aplicada solo a esta sesión: no se pudo guardar settings.json (${error.message})`, "warning");
					return;
				}
				ui.setTheme(name);
				before = ui.getTheme(name); previewed = false;
				const notice = await setHerdrTheme(name);
				if (notice) ui.notify(notice, "warning");
			};
			const palette: Row = {
				category: "Aspecto", label: "Paleta", hint: "←→ prueba · Enter la guarda (pi y herdr) · Esc la deja como estaba",
				choices: PALETTES.map(([value, label]) => ({ value, label })),
				get: () => shown, set: preview,
				run: () => { if (PALETTES.some(([name]) => name === shown)) void apply(shown!); },
			};
			const after = await ui.custom<(() => unknown) | undefined>(
				(tui, _theme, keys, done) => {
					const panel: CustomizePanel = new CustomizePanel(panelRows(ctx, palette, () => panel.dialogs(ui, tui, keys)), () => (shown ? ui.getTheme(shown) : undefined), done);
					return { render: (w) => panel.render(w), invalidate() {}, handleInput: (data) => { panel.handleInput(data); tui.requestRender(); } };
				},
				{ overlay: true, overlayOptions: { anchor: "center", width: 84, margin: 1 } },
			);
			if (previewed) {
				let saved: unknown;
				try { saved = JSON.parse(readFileSync(settings, "utf8")).theme; } catch { /* nothing saved */ }
				// By name pi also resumes following the terminal; it only writes nothing if that name is already saved.
				ui.setTheme(saved === before.name ? before.name : before);
			}
			// after this command has ended, so the next one does not start inside it
			if (after) setTimeout(after, 0);
		},
	});
}
