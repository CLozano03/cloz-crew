/** `/customize` (and `/settings`, see vim.ts): one panel for the harness (lib/customize.ts). */
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { homedir } from "node:os";
import { join } from "node:path";
import { getSupportedThinkingLevels } from "@earendil-works/pi-ai";
import { type ExtensionAPI, type ExtensionCommandContext, getAgentDir } from "@earendil-works/pi-coding-agent";
import { CustomizePanel, PALETTES, type Row, saveTheme, setHerdrTheme } from "../lib/customize.ts";
import { createProfile, openProfile, profileRows } from "./profiles.ts";
import { loadPrefs, prefs, setPref, type Prefs } from "../lib/prefs.ts";

// ui.theme is a proxy that setTheme does not accept; this is the instance behind it.
const THEME = Symbol.for("@earendil-works/pi-coding-agent:theme");
// Commands with their own row, so not listed again under Comandos.
const PLACED = new Set(["cc-tools", "cc-theme", "voice-settings", "transcribe", "ponytail", "skill-add", "usage", "tasks", "bg-tasks", "profiles", "model-switch"]);
const YES_NO = [{ value: true, label: "Sí" }, { value: false, label: "No" }];

/** Its own answer (environment, then its config file). */
function ponytailDefault(): string {
	try { return createRequire(import.meta.url)(join(getAgentDir(), "npm/node_modules/@dietrichgebert/ponytail/hooks/ponytail-config.js")).getDefaultMode(); } catch { return "full"; }
}

export default function customizeExtension(pi: ExtensionAPI) {
	loadPrefs();

	type Window = { dialogs: ReturnType<CustomizePanel["dialogs"]>; close: (after: () => unknown) => void };
	const panelRows = (ctx: ExtensionCommandContext, palette: Row, window: () => Window): Row[] => {
		const { ui } = ctx;
		const commands = pi.getCommands().filter((c) => c.source === "extension" && c.name !== "customize");
		const has = (name: string) => commands.some((c) => c.name === name);
		const submit = (text: string) => {
			const e: { text: string; sent?: boolean } = { text };
			pi.events.emit("cloz:submit", e);
			if (!e.sent) ui.setEditorText(text); // no Vim editor loaded: Enter runs it
		};
		/** Runs it now; one sent through the editor would wait for this command to end. */
		const runNow = (text: string) => pi.sendUserMessage(text, { expandPromptTemplates: true });
		const pref = (category: string, key: keyof Prefs, label: string, hint: string, choices: Row["choices"] = YES_NO): Row => ({
			category, label, hint, choices,
			get: () => prefs[key],
			set: (value) => {
				try { setPref(key, value); } catch (error: any) { ui.notify(`Cambio solo para esta sesión: no se pudo guardar (${error.message})`, "warning"); }
			},
		});
		const inside = (category: string, label: string, hint: string, flow: () => unknown): Row => ({
			category, label, hint,
			run: async () => { try { await flow(); } catch (error: any) { ui.notify(error.message, "error"); } },
		});
		/** Another extension's command, drawn in this window. */
		const command = (category: string, label: string, name: string, hint: string): Row[] =>
			has(name) ? [inside(category, label, hint, () => runNow(`/${name}`))] : [];
		/** pi's own menus cannot be drawn here. */
		const outside = (category: string, label: string, text: string, hint: string): Row => ({ category, label, hint, close: true, run: () => submit(text) });
		const pickModel = async () => {
			const scoped = ctx.scopedModels.map((s) => s.model);
			const models = new Map((scoped.length ? scoped : ctx.modelRegistry.getAvailable()).map((m) => [`${m.provider}/${m.id}`, m]));
			const pick = await window().dialogs.select("Modelo de esta sesión", [...models.keys()].sort(), { start: ctx.model && `${ctx.model.provider}/${ctx.model.id}` });
			if (pick && !(await pi.setModel(models.get(pick)!))) ui.notify(`Sin credenciales para ${pick}`, "warning");
		};
		const profileCtx = () => {
			const { dialogs } = window();
			const input = (title: string, value?: string) => dialogs.input(title, "", { value }); // starts with the current value, so Enter keeps it
			return { hasUI: true, ui: { ...dialogs, input }, scopedModels: ctx.scopedModels, modelRegistry: ctx.modelRegistry } as unknown as ExtensionCommandContext;
		};
		const addSkill = async () => {
			const root = join(homedir(), ".agents", "skills");
			const loaded = new Set(pi.getCommands().map((c) => c.name));
			const names = readdirSync(root).filter((n) => !n.startsWith("_") && !loaded.has(`skill:${n}`) && existsSync(join(root, n, "SKILL.md")));
			const pick = await window().dialogs.select("Añadir una skill a esta sesión", names);
			if (pick) window().close(() => submit(`/skill-add ${pick}`)); // it reloads, which closes every window
		};
		const mode = [...ctx.sessionManager.getBranch()].reverse().find((e: any) => e.type === "custom" && e.customType === "ponytail-mode") as any;
		let ponytail: string = mode?.data?.mode ?? ponytailDefault();
		const limits = (values: number[], unit: string) => values.map((value) => ({ value, label: `${value} ${unit}` }));
		return [
			palette,
			pref("Aspecto", "barCost", "Barra: coste", "Coste de la sesión en la barra de arriba"),
			pref("Aspecto", "barTokens", "Barra: tokens", "Tokens de entrada y salida en la barra"),
			pref("Aspecto", "barUsage", "Barra: uso", "Uso de la suscripción en la barra"),
			pref("Aspecto", "barCrew", "Barra: crew", "Resumen de los workers en la barra"),
			pref("Aspecto", "vim", "Vim", "Modos de Vim en el prompt; con No, escribes sin modos"),
			...command("Aspecto", "Conversación…", "cc-tools", "Enter: cómo se ven las tools, el thinking, los diffs y bash"),
			inside("Modelo", `Modelo: ${ctx.model?.id ?? "ninguno"}`, "Enter elige; solo esta sesión (/model para el habitual)", pickModel),
			{
				category: "Modelo", label: "Thinking", hint: "Solo esta sesión (/thinking para el habitual)",
				get choices() { return (ctx.model ? getSupportedThinkingLevels(ctx.model) : []).map((value) => ({ value, label: value })); },
				get: () => pi.getThinkingLevel(), set: (level) => pi.setThinkingLevel(level),
			},
			pref("Modelo", "modelSwitch", "Cambio por fase", "Opus piensa y Sonnet sigue tras DONE; solo dentro de herdr"),
			outside("Modelo", "Modelos de Ctrl+P ↗", "/scoped-models", "Qué modelos recorre Ctrl+P; menú de pi, cierra esta ventana"),
			...profileRows().map((p) => inside("Workers", `${p.name.padEnd(12)} ${p.model}${p.source === "user" ? " · tuyo" : ""}`, p.description, () => openProfile(profileCtx(), p.name))),
			inside("Workers", "+ Nuevo perfil", "Enter: nombre y perfil del que copiar", () => createProfile(profileCtx())),
			...command("Voz", "Ajustes de voz…", "voice-settings", "Enter: modelo, idioma, micrófono y atajo"),
			...(has("ponytail") ? [{
				category: "Agente", label: "Ponytail", hint: "Cuánto simplifica el código; solo esta sesión",
				choices: ["off", "lite", "full", "ultra"].map((value) => ({ value, label: value })),
				get: () => ponytail, set: (value: string) => { ponytail = value; runNow(`/ponytail ${value}`); },
			}] : []),
			...(has("skill-add") ? [inside("Agente", "Añadir skill…", "Enter: elige una de ~/.agents/skills; recarga la sesión", addSkill)] : []),
			pref("Agente", "toolMaxLines", "Salida: líneas", "Recorte de bash; los workers lo leen al arrancar", limits([100, 200, 400, 1000], "líneas")),
			pref("Agente", "toolMaxBytes", "Salida: tamaño", "Recorte de bash; los workers lo leen al arrancar", limits([10000, 20000, 40000, 80000], "bytes")),
			...command("Agente", "Uso de la suscripción…", "usage", "Enter: ventanas de 5 h y 7 días"),
			...command("Agente", "Tareas de fondo…", "tasks", "Enter: tareas en marcha y recientes"),
			...commands.filter((c) => !PLACED.has(c.name)).map((c): Row => ({
				category: "Comandos", label: `/${c.name}`, hint: c.description ?? "Enter lo deja escrito en el prompt", close: true,
				run: () => ui.setEditorText(`/${c.name} `),
			})),
			outside("Pi…", "Ajustes de pi ↗", "/settings", "El menú original de pi; cierra esta ventana"),
			outside("Pi…", "Atajos de teclado ↗", "/hotkeys", "Lista de atajos de pi; cierra esta ventana"),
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
			let giveBack: (() => void) | undefined;
			const after = await ui.custom<(() => unknown) | undefined>(
				(tui, _theme, keys, done) => {
					const panel: CustomizePanel = new CustomizePanel(() => panelRows(ctx, palette, () => ({ dialogs: panel.dialogs(ui, tui, keys), close: done })), () => (shown ? ui.getTheme(shown) : undefined), done);
					giveBack = panel.lend(ui, tui, keys);
					return { render: (w) => panel.render(w), invalidate() {}, handleInput: (data) => { panel.handleInput(data); tui.requestRender(); } };
				},
				{ overlay: true, overlayOptions: { anchor: "center", width: 84, margin: 1 } },
			).finally(() => giveBack?.());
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
