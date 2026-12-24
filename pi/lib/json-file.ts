import { mkdirSync, readFileSync, realpathSync, renameSync, rmSync, statSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";

/** Temp file and rename, on the symlink's target so the link survives. */
export function writeAtomic(path: string, data: string, encoding: BufferEncoding) {
	const real = realpathSync(path);
	const temp = `${real}.${process.pid}.tmp`;
	try {
		writeFileSync(temp, data, { encoding, mode: statSync(real).mode });
		renameSync(temp, real);
	} finally {
		rmSync(temp, { force: true });
	}
}

/** Sets the keys of `patch` and keeps the rest; creates the file if missing, throws (writing nothing) if unreadable. */
export function mergeJson(path: string, patch: object) {
	let saved = {};
	try {
		saved = JSON.parse(readFileSync(path, "utf8"));
	} catch (error: any) {
		if (error.code !== "ENOENT") throw error;
		mkdirSync(dirname(path), { recursive: true });
		writeFileSync(path, "{}", { flag: "wx" });
	}
	writeAtomic(path, JSON.stringify({ ...saved, ...patch }, null, 2) + "\n", "utf8");
}
