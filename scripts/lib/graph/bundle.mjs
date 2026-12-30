// node bundle.mjs: the LangGraph packages deps.mts loads, as one file (bootstrap.sh, after npm ci). --check: exit 1 without a usable one.
// The name holds the hash of the lock file and of this script, so a bundle made from others is never loaded.
import { createHash } from "node:crypto";
import { existsSync, readFileSync, realpathSync, renameSync, rmSync } from "node:fs";
import { fileURLToPath } from "node:url";

const hash = createHash("sha256");
for (const f of ["package-lock.json", "bundle.mjs"]) hash.update(readFileSync(new URL(f, import.meta.url)));
const dir = new URL("node_modules/.cloz/", import.meta.url); // npm ci removes it with the packages it was made from
export const bundle = new URL(`langgraph-${hash.digest("hex").slice(0, 16)}.mjs`, dir);

// realpath: run through a symlinked directory it must still build
if (process.argv[1] && existsSync(process.argv[1]) && realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) {
	if (process.argv[2] === "--check") process.exit(existsSync(bundle) ? 0 : 1);
	const { build } = await import("esbuild");
	const tmp = `${fileURLToPath(bundle)}.${process.pid}`;
	rmSync(dir, { recursive: true, force: true });
	await build({
		stdin: {
			contents: 'export * from "@langchain/langgraph"; export { SqliteSaver } from "@langchain/langgraph-checkpoint-sqlite";',
			resolveDir: fileURLToPath(new URL(".", import.meta.url)),
		},
		bundle: true, platform: "node", format: "esm", outfile: tmp, logLevel: "warning",
		banner: { js: 'import { createRequire } from "node:module"; const require = createRequire(import.meta.url);' },
		// saver.mts hands the saver its database: the native one it would open itself is never used
		plugins: [{ name: "no-better-sqlite3", setup(b) {
			b.onResolve({ filter: /^better-sqlite3$/ }, () => ({ path: "none", namespace: "none" }));
			b.onLoad({ filter: /./, namespace: "none" }, () => ({ contents: "module.exports = undefined;" }));
		} }],
	});
	renameSync(tmp, bundle); // never half a file under the name that is loaded
}
