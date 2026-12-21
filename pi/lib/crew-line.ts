// Passive crew summary for the topbar, from the dashboard's GET /overview. Pure: no I/O.
export interface CrewOverview { workers?: Record<string, number>; attention?: { last_event_at?: string | null }[]; stale?: unknown[] }
export interface CrewLine { text: string; urgent: boolean }

/** `crew ▶2 !1`: workers running, and failed/needs-review ones from the last `windowMs` plus stalled ones. null = nothing to say. */
export function crewLine(o: CrewOverview | undefined, now = Date.now(), windowMs = 2 * 3600_000): CrewLine | null {
	if (!o) return null;
	const running = o.workers?.running ?? 0;
	const need = (o.attention ?? []).filter((w) => w.last_event_at && now - Date.parse(w.last_event_at) < windowMs).length + (o.stale?.length ?? 0);
	if (!running && !need) return null;
	return { text: ["crew", running && `▶${running}`, need && `!${need}`].filter(Boolean).join(" "), urgent: need > 0 };
}
