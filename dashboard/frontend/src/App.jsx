import { useEffect, useMemo, useState, useCallback } from "react";

const get = (u) => fetch(u).then((r) => (r.ok ? r.json() : Promise.reject(new Error(u + " " + r.status))));
const STATUS_LABEL = { queued: "Queued", running: "Running", completed: "Completed", failed: "Failed", cancelled: "Cancelled", needs_review: "Needs review",
  todo: "Todo", in_progress: "In progress", blocked: "Blocked", review: "Review", done: "Done" };
const Badge = ({ s }) => <span className={"badge " + s}>{STATUS_LABEL[s] || s}</span>;
const act = (f) => ({ onClick: f, role: "button", tabIndex: 0, onKeyDown: (e) => { if (e.target === e.currentTarget && (e.key === "Enter" || e.key === " ")) { e.preventDefault(); f(e); } } });
const key = (w) => `${w.project}|${w.id}|${w.run}`;
const proj = (p) => (p || "").split("/").filter(Boolean).pop();
const ago = (t) => { if (!t) return "—"; const s = (Date.now() - new Date(t)) / 1000; return s < 60 ? "ahora" : s < 3600 ? `${Math.floor(s / 60)} min` : s < 86400 ? `${Math.floor(s / 3600)} h` : `${Math.floor(s / 86400)} d`; };
const dur = (w) => { if (!w.started_at) return "—"; const s = ((w.ended_at ? new Date(w.ended_at) : Date.now()) - new Date(w.started_at)) / 1000; return s < 3600 ? `${Math.floor(s / 60)} min` : `${(s / 3600).toFixed(1)} h`; };

// Re-fetches whenever the server pushes an event (SSE); one 15 s poll as safety net if the stream drops.
function useLive(fetchers) {
  const [data, setData] = useState({}); const [err, setErr] = useState(null); const [tick, setTick] = useState(0);
  useEffect(() => { const es = new EventSource("/stream"); es.onmessage = () => setTick((t) => t + 1); const i = setInterval(() => setTick((t) => t + 1), 15000); return () => { es.close(); clearInterval(i); }; }, []);
  useEffect(() => { Promise.all(Object.entries(fetchers).map(([k, u]) => get(u).then((v) => [k, v]))).then((e) => { setData(Object.fromEntries(e)); setErr(null); }).catch(setErr); }, [tick]); // eslint-disable-line
  return [data, err];
}

function useDismissed() {
  const [d, setD] = useState(() => new Set(JSON.parse(localStorage.getItem("dismissed") || "[]")));
  const dismiss = (ks) => setD((o) => { const n = new Set([...o, ...ks]); localStorage.setItem("dismissed", JSON.stringify([...n].slice(-500))); return n; });
  return [d, dismiss];
}

function setBadge(n) {
  document.title = n ? `(${n}) Cloz` : "Cloz";
  const c = n ? "#e5484d" : "#30a46c";
  document.querySelector("link[rel=icon]").href = "data:image/svg+xml," + encodeURIComponent(`<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16'><circle cx='8' cy='8' r='7' fill='${c}'/></svg>`);
}

function Workers({ data, filter, setFilter, go }) {
  const [q, setQ] = useState(""); const [p, setP] = useState("");
  const ws = (data.workers || []).filter((w) => (!filter || w.status === filter) && (!p || w.project === p) && (!q || (w.id + w.task_id + (w.branch || "")).includes(q)));
  const projects = [...new Set((data.workers || []).map((w) => w.project))];
  return (<section>
    <div className="filters"><select value={filter} onChange={(e) => setFilter(e.target.value)}><option value="">Todos los estados</option>{Object.keys(STATUS_LABEL).slice(0, 6).map((s) => <option key={s} value={s}>{STATUS_LABEL[s]}</option>)}</select>
      <select value={p} onChange={(e) => setP(e.target.value)}><option value="">Todos los proyectos</option>{projects.map((x) => <option key={x} value={x}>{proj(x)}</option>)}</select>
      <input placeholder="buscar id / rama" value={q} onChange={(e) => setQ(e.target.value)} /></div>
    <table><thead><tr><th>Estado</th><th>Worker</th><th>Proyecto</th><th>Perfil / modelo</th><th>Rama</th><th>Duración</th><th>Último evento</th></tr></thead><tbody>
      {ws.map((w) => <tr key={key(w)} {...act(() => go("worker", key(w)))}><td><Badge s={w.status} /></td><td><b>{w.id}</b>{w.run > 1 && <span className="muted"> #{w.run}</span>}</td><td>{proj(w.project)}</td>
        <td>{w.profile}<div className="muted small">{w.model}</div></td><td className="mono small">{w.branch}</td><td>{dur(w)}</td><td className="muted">{w.last_line || w.last_event}<div className="small">{ago(w.last_event_at)}</div></td></tr>)}
    </tbody></table>{ws.length === 0 && <p className="muted">Sin resultados.</p>}</section>);
}

function WorkerDetail({ id, back }) {
  const [project, wid, run] = id.split("|"); const [w, setW] = useState(null);
  useEffect(() => { get(`/workers/${project}/${wid}/${run}`).then(setW).catch(() => setW(false)); }, [id]); // eslint-disable-line
  if (w === false) return <p>No encontrado. <button className="link" onClick={back}>volver</button></p>; if (!w) return null;
  const f = (k, v) => v ? <><dt>{k}</dt><dd className="mono">{v}</dd></> : null;
  return (<section><button className="link" onClick={back}>← Workers</button><h2>{w.id} <Badge s={w.status} /></h2>
    <dl>{f("Proyecto", w.project)}{f("Tarea", w.task_id)}{f("Perfil", w.profile)}{f("Modelo", w.model)}{f("Skill", w.skill)}{f("Rama", w.branch)}{f("Worktree", w.worktree)}{f("Ticket", w.ticket)}
      {f("Inicio", w.started_at && new Date(w.started_at).toLocaleString())}{f("Fin", w.ended_at && new Date(w.ended_at).toLocaleString())}{f("Duración", dur(w))}{f("Motivo", w.reason)}</dl>
    {w.report ? <><h3>Informe final</h3><pre>{w.report}</pre></> : <p className="muted">Sin informe todavía.</p>}
    <h3>Historial</h3>{w.events.map((e, i) => <div key={i} className="row"><span className="muted mono">{new Date(e.ts).toLocaleTimeString()}</span><b>{e.type}</b><span className="grow muted">{e.data.line || e.data.reason || e.data.status || ""}</span></div>)}</section>);
}

const COLS = [["todo", "Por hacer", ["todo", "in_progress"]], ["review", "En revisión", ["review"]], ["blocked", "Bloqueadas", ["blocked"]], ["done", "Hechas", ["done"]]];
const RECENT = 7 * 86400e3; const recent = (t) => Date.now() - new Date(t.updated_at) < RECENT;
const HEALTH_LABEL = { red: "te necesita", blue: "en marcha", amber: "pendiente", green: "al día" };
const HEALTH = { red: "#e5484d", amber: "#f5a524", green: "#30a46c", blue: "#3e8bff" };

// Per-project roll-up from /tasks + /workers + /backlog + /overview, so the map needs no extra endpoint.
function rollup(data, dismissed) {
  const m = new Map(); const P = (k) => { if (!m.has(k)) m.set(k, { project: k, t: { todo: 0, review: 0, blocked: 0, done: 0 }, running: 0, last: null, pending: 0, alerts: 0, line: "", alert: null, runId: "", next: null }); return m.get(k); };
  for (const t of data.tasks || []) { const r = P(t.project), st = t.status === "in_progress" ? "todo" : t.status; if (st in r.t && (st === "done" || recent(t))) r.t[st]++; if (!r.last || t.updated_at > r.last) r.last = t.updated_at; }
  for (const w of data.workers || []) if (w.status === "running") { const r = P(w.project); r.running++; r.line = w.last_line || r.line; r.runId = r.runId || w.id; }
  for (const b of [...(data.backlog || [])].sort((x, y) => (x.id < y.id ? -1 : 1))) if (b.state === "pending") { const r = P(b.project); r.pending++; if (!r.next && !b.blocked_by) r.next = b; }
  const o = data.overview; if (o) { for (const w of o.attention) if (!dismissed.has(key(w))) { const r = P(w.project); r.alerts++; r.alert = r.alert || { t: `${w.status === "failed" ? "falló" : "revisar"} ${w.id}`, at: w.last_event_at, w }; }
    for (const w of o.stale) { const r = P(w.project); r.alerts++; r.alert = r.alert || { t: `sin actividad ${w.id}`, at: w.last_event_at, w }; }
    for (const d of o.decisions_open) { const r = P(d.project); r.alerts++; r.alert = r.alert || { t: `tu decisión: ${d.title}`, at: d.opened_at }; } }
  for (const r of m.values()) { r.health = r.alerts || r.t.blocked ? "red" : r.running ? "blue" : r.t.review || r.t.todo || r.pending ? "amber" : "green"; r.weight = 1 + Math.sqrt(r.pending + r.t.todo + r.t.review + r.t.blocked) + 2 * r.running; }
  return [...m.values()].sort((a, b) => ["red", "blue", "amber", "green"].indexOf(a.health) - ["red", "blue", "amber", "green"].indexOf(b.health) || (b.last || "").localeCompare(a.last || ""));
}

function NeedsYou({ data, dismissed, dismiss, go, pins }) {
  const o = data.overview; if (!o) return null;
  const mine = (x) => !pins || !pins.size || pins.has(x.project);
  const att = o.attention.filter((w) => !dismissed.has(key(w)) && mine(w));
  const items = [...att.map((w) => ({ k: key(w), seen: key(w), c: "red", t: `${w.status === "failed" ? "falló" : "revisar"}: ${w.id}`, p: w.project, go: () => go("worker", key(w)) })),
    ...o.stale.filter(mine).map((w) => ({ k: "s" + key(w), c: "amber", t: `sin actividad: ${w.id}`, p: w.project, go: () => go("worker", key(w)) })),
    ...o.decisions_open.filter(mine).map((d) => ({ k: "d" + d.id, c: "amber", t: `decisión: ${d.title}`, p: d.project, go: () => go("project", d.project) }))];
  if (!items.length) return <div className="needs ok">✓ Nada te necesita ahora mismo</div>;
  return <div className="needs"><b>Te necesita ({items.length})</b>{items.slice(0, 8).map((i) => <span key={i.k} className="nchip" style={{ borderColor: HEALTH[i.c] }} {...act(i.go)}>{proj(i.p)} · {i.t}{i.seen && <button className="link" onClick={(e) => { e.stopPropagation(); dismiss([i.seen]); }}>visto</button>}</span>)}{items.length > 8 && <span className="muted">+{items.length - 8}</span>}</div>;
}

function usePins() {
  const [pins, setP] = useState(() => new Set(JSON.parse(localStorage.getItem("pins") || "[]")));
  const toggle = (k) => setP((o) => { const n = new Set(o); n.has(k) ? n.delete(k) : n.add(k); localStorage.setItem("pins", JSON.stringify([...n])); return n; });
  return [pins, toggle];
}

// One sentence per project, by priority: needs you > running > next ticket > idle. Counts live inside the project.
function statusOf(r) {
  if (r.alert) return { c: "red", t: r.alert.t, hint: ago(r.alert.at) };
  if (r.t.blocked) return { c: "red", t: `${r.t.blocked} tarea(s) bloqueada(s)`, hint: "" };
  if (r.running) return { c: "blue", t: `▶ ${r.runId}`, hint: r.line };
  if (r.t.review) return { c: "amber", t: `${r.t.review} en revisión`, hint: "" };
  if (r.next) return { c: "grey", t: `siguiente: ${r.next.title}`, hint: r.next.feature };
  return { c: "grey", t: r.last ? `sin actividad hace ${ago(r.last)}` : "sin actividad", hint: "" };
}

function Tile({ r, pinned, toggle, go }) {
  const st = statusOf(r); const old = !r.running && !r.alert && (!r.last || Date.now() - new Date(r.last) > RECENT);
  return (<div className={"prow" + (old ? " old" : "")} onClick={() => go("project", r.project)}>
    <i className="pdot" style={{ background: HEALTH[st.c] || "var(--line)" }} /><b className="pname">{proj(r.project)}</b>
    <span className="grow ptext">{old ? (r.last ? `sin actividad hace ${ago(r.last)}` : "sin actividad") : st.t}{!old && st.hint && <span className="muted"> · {st.hint}</span>}</span>
    <span className="star" title={pinned ? "quitar de mis proyectos" : "añadir a mis proyectos"} onClick={(e) => { e.stopPropagation(); toggle(r.project); }}>{pinned ? "★" : "☆"}</span></div>);
}

// "Mis proyectos" = the ones you star (saved in this browser). Everything else, minus temp dirs, sits in a collapsed list.
function Projects({ data, dismissed, dismiss, go }) {
  const [pins, toggle] = usePins(); const [more, setMore] = useState(false);
  const all = rollup(data, dismissed).filter((r) => r.project.startsWith("/home") || pins.has(r.project));
  const mine = all.filter((r) => pins.has(r.project)), rest = all.filter((r) => !pins.has(r.project));
  const running = (data.workers || []).filter((w) => w.status === "running" && (!pins.size || pins.has(w.project)));
  return (<>
    <NeedsYou data={data} dismissed={dismissed} dismiss={dismiss} go={go} pins={pins} />
    <h2>Mis proyectos <span className="legend"><i style={{ background: HEALTH.red }} /> te necesita <i style={{ background: HEALTH.blue }} /> en marcha <i style={{ background: HEALTH.amber }} /> pendiente <i style={{ background: HEALTH.green }} /> al día</span></h2>
    {mine.length === 0 && <p className="muted">Todavía no has elegido ninguno: pulsa ☆ en los proyectos de abajo que te interesen ahora.</p>}
    <div className="plist">{mine.map((r) => <Tile key={r.project} r={r} pinned toggle={toggle} go={go} />)}</div>
    <section><h2><button className="link" onClick={() => setMore(!more)}>{more ? "▾" : "▸"} Otros proyectos ({rest.length})</button></h2>
      {(more || mine.length === 0) && <div className="plist">{rest.map((r) => <Tile key={r.project} r={r} toggle={toggle} go={go} />)}</div>}</section>
    <section><h2>Corriendo ahora</h2>{running.length === 0 && <p className="muted">Ningún worker en marcha{pins.size ? " en tus proyectos" : ""}.</p>}
      {running.map((w) => <div key={key(w)} className="row" {...act(() => go("worker", key(w)))}><Badge s="running" /><b>{w.id}</b><span className="muted">{proj(w.project)}</span><span className="grow">{w.last_line}</span><span className="muted">{dur(w)}</span></div>)}</section>
  </>);
}

function ProjectBoard({ project, data, go }) {
  const ts = (data.tasks || []).filter((t) => t.project === project && (t.status === "done" || recent(t)));
  const running = (data.workers || []).filter((w) => w.project === project && w.status === "running");
  const pend = (data.backlog || []).filter((b) => b.project === project && b.state === "pending");
  return (<section><button className="link" onClick={() => go("projects")}>← Proyectos</button><h2>{proj(project)} <span className="muted small mono">{project}</span></h2>
    {running.length > 0 && <p>{running.map((w) => <span key={w.id} className="chip" {...act(() => go("worker", key(w)))}><Badge s="running" /> {w.id} <span className="muted small">{w.last_line}</span></span>)}</p>}
    <div className="kanban">
      <div className="col"><h3>Sin lanzar <span className="muted">{pend.length}</span></h3>
        {pend.map((b) => <div key={b.feature + b.id} className="tcard"><b className="small">{b.title}</b><div className="muted small">{b.feature}{b.blocked_by && ` · espera: ${b.blocked_by}`}</div></div>)}</div>
      {COLS.map(([k, label, sts]) => { const c = ts.filter((t) => sts.includes(t.status)); return (
      <div key={k} className="col"><h3>{label} <span className="muted">{c.length}</span></h3>
        {c.slice(0, k === "done" ? 15 : 100).map((t) => <div key={t.id} className="tcard"><b className="small">{t.id}</b>{t.feature && <div className="muted small">{t.feature}</div>}
          <div>{t.workers.map((w) => <span key={w.id + w.run} className="chip" {...act(() => go("worker", `${t.project}|${w.id}|${w.run}`))}><Badge s={w.status} /></span>)}</div>
          <div className="muted small">{ago(t.updated_at)}</div></div>)}
        {k === "done" && c.length > 15 && <div className="muted small">+{c.length - 15} anteriores</div>}</div>); })}</div></section>);
}

function Activity({ data, limit }) {
  const [type, setType] = useState("");
  const ev = (data.events || data.overview_events || []).filter((e) => !type || e.type.startsWith(type)).slice(0, limit || 100);
  return (<section><h2>Actividad</h2>
    {!limit && <div className="filters"><select value={type} onChange={(e) => setType(e.target.value)}><option value="">Todos</option><option value="worker.">worker</option><option value="git.">git</option><option value="decision.">decision</option></select></div>}
    {ev.map((e) => <div key={e.id} className="row"><span className="muted mono">{new Date(e.ts).toLocaleTimeString()}</span><b>{e.type}</b><span>{e.worker_id}</span><span className="muted">{proj(e.project)}</span>
      <span className="grow muted">{e.data.line || e.data.reason || e.data.branch || e.data.title || ""}</span></div>)}
    {ev.length === 0 && <p className="muted">Sin eventos.</p>}</section>);
}

export default function App() {
  const [data, err] = useLive({ overview: "/overview", workers: "/workers", tasks: "/tasks", events: "/events?limit=200", backlog: "/backlog" });
  const [dismissed, dismiss] = useDismissed();
  const [view, setView] = useState(location.hash.slice(1) || "projects"); const [arg, setArg] = useState(""); const [filter, setFilter] = useState("");
  const go = useCallback((v, a = "") => { setView(v); setArg(a); if (v === "workers") setFilter(a); }, []);
  const attention = useMemo(() => (data.overview ? data.overview.attention.filter((w) => !dismissed.has(key(w))).length + data.overview.stale.length : 0), [data, dismissed]);
  useEffect(() => setBadge(attention), [attention]);
  const nav = [["projects", "Proyectos"], ["workers", "Workers"], ["activity", "Activity"]];
  return (<div className="app"><aside><h1>Cloz</h1>
    {nav.map(([v, l]) => <a key={v} className={view === v || (v === "workers" && view === "worker") || (v === "projects" && view === "project") ? "on" : ""} {...act(() => { go(v); location.hash = v; })}>{l}{v === "projects" && attention > 0 && <span className="dot">{attention}</span>}</a>)}</aside>
    <main>{err && <div className="warn">Backend no disponible ({String(err.message)}). Reintentando…</div>}
      {view === "projects" && <Projects data={data} dismissed={dismissed} dismiss={dismiss} go={go} />}
      {view === "project" && <ProjectBoard project={arg} data={data} go={go} />}
      {view === "workers" && <Workers data={data} filter={filter} setFilter={setFilter} go={go} />}
      {view === "worker" && <WorkerDetail id={arg} back={() => go("workers")} />}
      {view === "activity" && <Activity data={data} />}
    </main></div>);
}
