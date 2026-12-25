// Shared holder: usage.ts writes the latest subscription reading, the header row reads it at render time.
// On globalThis: pi loads each extension with its own copy of this module.
import type { Reading } from "./usage-panel.ts";
export const usageState: { reading?: Reading } = ((globalThis as any)[Symbol.for("cloz-pi:usage")] ??= {});
