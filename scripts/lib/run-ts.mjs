// run-ts.mjs <module.mts> [args...]: run a TypeScript script with Node's type stripping, or say why it cannot.
// Plain JS on purpose: it must load on the Node that is too old for the .mts.
if (!process.features.typescript) {
	console.error(`cloz: Node 22.18 or newer is needed to run TypeScript directly (found ${process.version}); upgrade node.`);
	process.exit(1);
}
const [name] = process.argv.splice(2, 1);
// Keeps the type-stripped code on disk (Node's own cache in tmp): without it every run strips it again.
(await import("node:module")).enableCompileCache?.();
// Some Node versions warn that type stripping is experimental; that would change the commands' output.
const warn = process.emitWarning;
process.emitWarning = (w, ...a) => { if (!/Type Stripping|SQLite is an experimental/.test(String(w))) warn.call(process, w, ...a); };
const module = await import(new URL(name, import.meta.url).href);
// A module that others import exports main instead of running on load.
await module.main?.(process.argv.slice(2));
