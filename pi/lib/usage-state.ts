// Shared holder: usage.ts writes the latest subscription reading, the header row reads it at render time.
import type { Reading } from "./usage-panel.ts";
export const usageState: { reading?: Reading } = {};
