// Shared holder: extensions write it on agent lifecycle events, the prompt editor reads it at render time.
// No timers, no polling; writers request a TUI render on change.
export const agentState = { working: false };
