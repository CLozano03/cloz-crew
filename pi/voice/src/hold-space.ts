import { isKeyRelease, matchesKey } from "@earendil-works/pi-tui";

// Terminals report no "key held": a held key is a burst of auto-repeats, far faster than typing.
const REPEAT_GAP_MS = 120;
const REPEATS_TO_START = 12;

/** Watches input for a held Space. Repeats are consumed, so only a couple of spaces reach the editor. */
export function holdSpaceDetector(start: () => void, now: () => number = () => performance.now()) {
  let last = -Infinity;
  let repeats = 0;
  return (data: string): { consume: true } | undefined => {
    if (isKeyRelease(data)) return;
    if (!matchesKey(data, "space")) {
      last = -Infinity;
      return;
    }
    const at = now();
    repeats = at - last < REPEAT_GAP_MS ? repeats + 1 : 0;
    last = at;
    if (repeats === 0) return;
    if (repeats === REPEATS_TO_START) start();
    return { consume: true };
  };
}
