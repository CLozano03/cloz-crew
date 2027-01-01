// Loaded by test.sh: packages that are not found from the repo are looked up in the cloz-pi runtime ($CLOZPI_RUNTIME, a node_modules dir).
// A link at pi/node_modules did this before; leftovers of other tools and two runs at once broke it.
import { registerHooks } from "node:module";
import { pathToFileURL } from "node:url";

const runtime = pathToFileURL(`${process.env.CLOZPI_RUNTIME}/`).href;
registerHooks({
	resolve(specifier, context, next) {
		try { return next(specifier, context); }
		catch (e) {
			if (e.code !== "ERR_MODULE_NOT_FOUND" && e.code !== "MODULE_NOT_FOUND") throw e;
			const inside = specifier.match(/^(?:\.\.?\/)+node_modules\/(.+)/); // a file no package exports
			if (inside) return next(new URL(inside[1], runtime).href, context);
			if (/^(\.|\/|[a-z]+:)/.test(specifier)) throw e;
			return next(specifier, { ...context, parentURL: new URL("../test.mjs", runtime).href });
		}
	},
});
