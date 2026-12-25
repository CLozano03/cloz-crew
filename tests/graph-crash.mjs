// Preloaded (NODE_OPTIONS=--import) into cloz-finish (finish-graph-*.test.sh): counts everything it does to the outside world (file writes, commands,
// database saves) and kills it with SIGKILL just before number CRASH_AT. Without CRASH_AT it only writes the count to CRASH_COUNT.
import cp from "node:child_process";
import fs from "node:fs";
import { syncBuiltinESMExports } from "node:module";
// CRASH_ONLY=<arg>: armed only in the process run with that argument, e.g. the --accept that cloz-decide starts.
if (!process.env.CRASH_ONLY || process.argv.includes(process.env.CRASH_ONLY)) {
	const at = Number(process.env.CRASH_AT || 0), out = process.env.CRASH_COUNT;
	delete process.env.NODE_OPTIONS; delete process.env.CRASH_AT; delete process.env.CRASH_COUNT;
	let n = 0;
	globalThis.crashTick = () => { if (++n === at) process.kill(process.pid, "SIGKILL"); };
	const write = fs.writeFileSync;
	for (const [mod, names] of [[fs, ["writeFileSync", "renameSync", "rmSync", "appendFileSync"]], [cp, ["spawnSync"]]])
		for (const name of names) { const f = mod[name]; mod[name] = (...a) => { globalThis.crashTick(); return f(...a); }; }
	syncBuiltinESMExports();
	if (out) process.on("exit", () => write(out, String(n)));
}
