# Revisión de la documentación de Cloz Crew contra el código

**Qué comprobé.** Leí README, AGENTS, memory, docs/*.md, research, decisions, pi/README y VENDORED, rules/README y las skills cloz-orchestrate, worker-report, plan, tutorial (con LESSONS), dream y tidy. En código leí `spawn.sh`, `finish.sh`, `decide.sh`, `heartbeat.sh`, `ticket-check.sh`, `start.sh`, `bootstrap.sh`, `budget-watch.sh`, los perfiles, `crew-inbox.ts`, las cabeceras de casi todos los `scripts/*.sh` y las partes de `lib.sh`, `lib/agent-state.sh`, `guard.ts`, `status.sh`, `await.sh`, `quota.sh`, `budget.sh` y `place.sh` que cito.

**Qué no comprobé.** No ejecuté nada: no tengo shell. Tampoco leí:
- `tests/*`, salvo tres líneas de `decide.test.sh`;
- `dashboard/*`;
- `web.py` y el cuerpo de `queue.sh`, `wt.sh` y `policy-check.sh`;
- las skills spec, tickets, implement, handoff, triage, wayfinder y grill-to-learn;
- `docs/incidents/*` (solo los títulos) y `docs/explore/*`.

Las líneas citadas salen de grep. Donde no las tengo, doy fichero y función.

---

## 1. MAPA (de principio a fin)

**Roles**
- Orquestador: la única sesión que habla contigo. Es clozpi dentro de herdr y no implementa (`skills/cloz-orchestrate/SKILL.md:6`).
- Worker: agente nuevo con UNA skill y UN ticket. Su reporte va en `$CLOZ_DIR/inbox/<id>.md` y mide ≤15 líneas (`skills/cloz-worker-report/SKILL.md:6-8`).
- Perfil: fija modelo, tools, skills, `DENY` y `EXTENSIONS` (`profiles/*.conf`; resolución en `scripts/profiles.sh:2-5`). Tu carpeta `~/.config/cloz/profiles` gana a la del repo (`profiles.sh:3`).
- Hay 9 perfiles: explore, implement, review, verify, tidy, triage, docs, security y migrate. Solo `review` tiene `DENY=push,merge,send` (`profiles/review.conf:9`).

**Estado**
- Vive fuera del repo, en `$CLOZ_DIR=${CLOZ_ORCH_DIR:-$CLOZ_HOME/<repo>-<cksum>}` (`scripts/lib.sh:6`).
- Las decisiones son globales, en `$CLOZ_HOME/decisions/` (`decide.sh:~25`).

**Planificación**
- `/cloz-plan` encadena `grilling` + `domain-modeling`, `cloz-spec`, `cloz-tickets` y `cloz-ticket-check` (`skills/cloz-plan/SKILL.md:8-11`).
- Cada paso se imprime, se aprueba con un formulario y se registra con `cloz-phase approve` (`phase.sh:2-4`). Eso escribe `.scratch/<f>/.approved`.
- Un ticket es válido si cumple cinco condiciones (`ticket-check.sh:5-9`):
  - está en `.scratch/<f>/issues/NN-*.md`;
  - tiene `Blocked by`;
  - tiene un `- [ ]`;
  - existe `spec.md`;
  - `.approved` contiene `spec` y `tickets`.
- Si falla, sale con código 6.
- El guard bloquea escribir `issues/` antes de aprobar `tickets` (`guard.ts:78`) y bloquea `cloz-phase approve` sin un formulario respondido (`guard.ts:57,68`).

**Spawn** (`scripts/spawn.sh`)
1. Gate de ticket (líneas 16-21). `tidy` y `explore` están exentos (líneas 18 y 21).
2. Nombre de agente derivado `<perfil>-<id>` (`lib/names.sh`).
3. Gates de presupuesto (`budget.sh --check`, exit 3) y cuota (`quota.sh check`, exit 5). Si bloquean, el spawn se encola con exit 4 (línea 33).
4. Perfil y skills por ruta (líneas 48-70).
5. Worktree propio si el perfil tiene `edit` y el ticket está en `.scratch` (línea 71). Rama `cloz/<feature>/<id>`, integración en `feat/<feature>` (`wt.sh:2-7`).
6. Ubicación: workspace por proyecto y pestaña `worker-<perfil>`, con 4 paneles como máximo (`place.sh:3-8`).
7. Registro en `panes/`, `agents/`, `roots/` y `orchs/` (líneas ~83-88).
8. Arranque de pi con `CLOZ_WORKER=1`, `CLOZ_DENY` y `CLOZ_DIR`, espera a `interactive_ready` y envío del prompt, con hasta 3 reintentos (líneas 90-117).
9. `quota record`, `usage-log start`, `jira move` y `emit worker.started`.

**Presupuesto y cola**
- `budget.sh` suma unidades ponderadas por modelo y mira el % real del plan (`budget.sh:2-6`).
- Bloquea a `BLOCK_AT×LIMIT` o a `BLOCK_PCT`=90 (5 h) / `BLOCK_PCT_7D`=95 (`budget.sh:11,47-51`).
- Las cuotas por defecto son 8 por hora, 60 por día y 4 concurrentes (`quota.sh:8`).
- `queue.sh` guarda los spawns bloqueados y `cloz-spawn --drain` los lanza (`spawn.sh:9`).

**Entrega de reportes**
- La extensión `pi/extensions/crew-inbox.ts` corre en el orquestador, no en los workers (`crew-inbox.ts:64`).
- Cada 4 s mira `inbox/`. Un reporte nuevo ejecuta `finish.sh <id>` y se lo empuja al orquestador (líneas 23, 124-130).
- Exporta `CLOZ_ORCH_DIR` y `CLOZ_PUSH=1` (líneas 93-94). Con `CLOZ_PUSH=1`, `cloz-await` se niega a bloquear (`await.sh:7-9`).
- Solo recibe el reporte el panel que lanzó al worker (`orchs/<id>`, `crew-inbox.ts:foreign`, línea 124).
- Si el worker no tiene reporte ni agente, ejecuta `finish.sh --dead` (líneas 146-153). Si herdr lo marca `blocked`, avisa (línea 154).

**`finish.sh`**
- Puerta de reporte: debe haber un `STATUS` válido y un DONE con `EVIDENCE`, `CHECKS` o `COMMIT` (línea 20).
- Puerta de política: `policy-check.sh`, que aplica `rules/secrets.rule` y el `Scope:` del ticket. Si hay infracción, sale con código 7 y el reporte pasa a BLOCKED (línea 27).
- Merge del worktree a `feat/<f>` (línea 30). Un conflicto da código 8.
- Después: espejo de Jira (línea 35), `usage-log`, `emit` y cierre del pane.
- Revisor automático: un DONE limpio lanza UN worker `<id>-review` con el perfil `review` (líneas 51-60). `CLOZ_AUTO_REVIEW=0` lo desactiva.
- Si el revisor falla, abre una decisión para ti.

**Decisiones** (`scripts/decide.sh`)
- `new` (línea 69) acepta `--why` y `--example` (línea 73).
- Calcula una puntuación con jevos (`score`, línea 55) que marca `escalation` act o ignore. Nunca cierra nada.
- `sweep` (líneas 39-53):
  - responde con su default una decisión `whenever` caducada;
  - marca STALE las demás caducadas;
  - marca STALE si el worker informó DONE después de preguntar o si falta el agente pero queda su `panes/<id>` (líneas 49-53).
- `pending --json` (línea 109) imprime un JSON por línea, con ≤4 preguntas cada uno (línea 129). Las obsoletas van juntas en una pregunta `stale` (línea 126).
- `answer` mueve el fichero a `done/` y avisa al worker con `send.sh` (líneas 29-37).

**Mensajería** (`send.sh`)
- Si el worker tiene `steer/<agent>/.alive` fresco (<15 s), el mensaje va a su buzón y lo entrega `worker-mailbox.ts` (`send.sh:16-17`).
- Si no, usa `herdr agent prompt`.
- `cloz_send` es la herramienta nativa del orquestador (`steer-command.ts:26`).

**Estado y progreso**
- `progress.sh` añade líneas a `$CLOZ_DIR/log/<id>.log`.
- `status.sh` calcula DONE, FAIL, BLOCKED, RUNNING, DEAD, QUEUED, READY y WAITING solo con lo que ya existe (`status.sh:2-12`).
- `lib/agent-state.sh` deriva los 6 estados de agente (`agent-state.sh:11-35`) y lo usan `status --json`, `cloz-web` y el latido.

**Heartbeat** (`scripts/heartbeat.sh`)
- Se ejecuta cada 5 min desde `crew-inbox.ts:25,139` mientras haya `panes/` (orquestador abierto).
- También puede correrlo un timer systemd por proyecto (`deploy/cloz-heartbeat@.timer:4-5`, `.service:5-6`).
- Para cada worker `trabajando`, calcula la señal más reciente (líneas 15-19): mtime del `panes/<id>`, del log de progreso, de las ediciones del worktree y de su último commit.
- Con ≥`CLOZ_SILENT_MIN`=20 min de silencio, envía hasta `CLOZ_PING_MAX`=2 pings (línea 24).
- Después abre una decisión `whenever` con `--worker` (línea 27). El sweep de #5 la marca STALE si el worker acaba solo.
- Al orquestador solo le llega la línea "decision filed" (`crew-inbox.ts:139-145`).

**Presupuesto en marcha**
- `budget-watch.sh`, cada 150 s desde la extensión (`crew-inbox.ts:24`), abre UNA decisión `now` si se pasa el límite. Nunca mata workers.

**Dream** (`scripts/dream.sh`)
- `due` = 12 h desde `dream/last` (línea 46).
- `run` lo ejecuta un timer cada 6 h (`deploy/cloz-dream@.timer:2-5`): recoge un digest y lanza un worker pi headless con la skill `cloz-dream`. El parche va a una decisión de tipo `approval`.

**Dashboard y otros**
- `cloz-panel` y `cloz-dashboard` apuntan a `dashboard.sh` (`bootstrap.sh:21`).
- `emit.sh` escribe `events.jsonl`, que alimenta el dashboard.
- `cloz-web` (`web.sh`) lee el estado y no lo toca.

**Instalación**
- `bootstrap.sh` enlaza cada `scripts/*.sh` como `cloz-<nombre>` (línea 20) y las skills (líneas 15-17).
- Instala el runtime de pi con `npm install` (línea 28) y jevos.

---

## 2. ORDEN DE LECTURA

1. `README.md`: idea, comandos y qué doc leer.
2. `AGENTS.md` y `memory/INDEX.md`: reglas de agente (4 secciones y un índice casi vacío).
3. `docs/TUTORIAL.md` (o `/cloz-tutorial`): sandbox seguro, en español. Con los errores de §3.
4. `docs/GUIDE.md`: modelo mental, perfiles, spawn, decisiones, presupuesto, estado.
5. `docs/REFERENCE.md`: tabla de comandos y errores.
6. `skills/cloz-orchestrate`, `cloz-worker-report`, `cloz-plan` y `docs/ORCHESTRATE-REF.md`: lo que sigue el modelo, tal cual.
7. `docs/GATES.md`: puertas de spec, reporte y política, reglas, worktrees y doctor.
8. `docs/STEERING.md`: `cloz-send` y el buzón del worker.
9. `docs/DECISION-MODEL.md`: jevos, qué está conectado y qué no.
10. `docs/DREAMING.md`: memoria fuera de banda (parte desfasada, ver §3).
11. `docs/ROADMAP.md`: qué está hecho y qué no (la fuente más actual del estado).
12. `docs/research/rgpb-vs-cloz.md`: contexto histórico de las ideas (cuadros de estado desfasados).
13. `pi/README.md`, `pi/VENDORED.md`, `rules/README.md`: clozpi, código copiado y formato de reglas.
14. Archivo histórico: `docs/incidents/*`, `docs/decisions/*`, `docs/handoff-memory-design.md`, `docs/explore/*`.

---

## 3. DISCREPANCIAS

Verificadas, salvo las marcadas "no comprobado".

| # | Doc dice | Código dice | Corrección |
|---|---|---|---|
| 1 | `GUIDE.md:166`: "Known gap: STALE solo por caducidad" | `decide.sh:49-53` marca STALE por worker DONE o ausente | Borrar el aviso. Documentar `stale_reason` y que `list` y `pending` barren pero `--no-sweep` no. |
| 2 | `REFERENCE.md:37-40`: `new` sin `--why/--example`. `sweep` sin la parte de worker. `pending` sin lotes. Faltan `score` y `mark` | `decide.sh:73,49-53,126-129,135-136` | Añadir las flags, el formato por lotes de 4 y la pregunta `stale` (hay que responder `obsolete` a cada id). Añadir `list --no-sweep/--project` y `score`/`mark`. |
| 3 | `GUIDE.md:112` y `GATES.md:9` (fila Spec): ticket válido = forma (+ `spec.md`) | `ticket-check.sh:9,24-25` exige también `.approved` con `spec` y `tickets` | Documentar el 5.º requisito y `cloz-phase approve`. |
| 4 | `TUTORIAL.md:53-77`: sandbox a mano, `cloz-ticket-check` da "ahora 0" | Ese sandbox no crea `spec.md` ni `.approved` (`ticket-check.sh:24-27`), así que da 6 | Añadir `touch .scratch/demo/spec.md; printf 'spec\ntickets\n' > .scratch/demo/.approved`. El tutorial guiado sí lo hace (`tutorial.sh:28`). Cambiar también `TUTORIAL.md:60`. |
| 5 | `GUIDE.md:54`: "tidy necesita un ticket mínimo" | `spawn.sh:18,21`: `tidy` (ticket opcional) y `explore` (brief libre) están exentos del gate | Eliminar el "Known gap". Documentar la exención de `explore`. |
| 6 | `GUIDE.md:33`: claves de perfil sin `DENY` ni `PACKAGES` | `profiles.sh:5` las define. `DENY` solo lo usa `review` (`review.conf:9`) | Añadir `DENY` (push, merge, send; lo aplica el guard, `guard.ts:12,47,65`) y `PACKAGES`. |
| 7 | `README.md:100`: `profiles/` = 6 perfiles. `README.md:35` nombra otros 3. `GUIDE.md:~28` lista 9 | Existen 9 (`profiles/*.conf`) | Unificar a los 9. |
| 8 | `DREAMING.md:34,62`: "24 h" | Timer cada 6 h con `due` a 12 h (`cloz-dream@.timer:2-5`, `dream.sh:3,46`, `start.sh:15`) | Cambiar a 6 h y 12 h. |
| 9 | `DREAMING.md:14-15`: "falta instalar el timer" y "no existe dream/last" | En la conversación se vio `cloz-dream@home-cesar-cloz\x2dcrew.timer` activo. No comprobé `dream/last` | Revalidar el estado real y actualizar la tabla. |
| 10 | `DREAMING.md:111,143`: "Diseño de memory/ (acordado, sin implementar)" y `INDEX.md` "vacío" | `memory/INDEX.md` ya tiene una entrada (`rules-preferences.md`) | Poner la fecha y el estado real. |
| 11 | `rgpb-vs-cloz.md:89-93,102-105,110`: "no hay enforcement por rol", "no se lanzan solos", "no hay progreso intermedio", propuestas 1, 2, 4 y 9 como "Propuesta" | Ya existen: `DENY`/`guard.ts`, `finish.sh:51-60`, `progress.sh`, `heartbeat.sh` | Marcarlas como hechas con puntero a `ROADMAP.md`, o poner un banner "histórico; el estado manda ROADMAP". |
| 12 | `DECISION-MODEL.md:65`: "Stale decisions: planned, not wired" | La capa de script ya existe en `decide.sh:39-53`. La capa con modelo sigue sin conectar | Aclarar: script hecho, modelo pendiente. |
| 13 | `handoff-memory-design.md:5`: "Ya hecho, sin commitear" | No comprobé el estado de git | Si ya se hizo el diseño, archivar. El diseño está en `DREAMING.md`. |
| 14 | `REFERENCE.md:3`: enlace `../../docs/GUIDE.md` | El fichero está en `docs/` | Usar `GUIDE.md`. |
| 15 | `REFERENCE.md:12-15` (formato de reporte): sin `NEXT:`, `EVIDENCE:` ni `COMMIT:` | `worker-report/SKILL.md:7` define `NEXT:`. `finish.sh:20` acepta EVIDENCE, CHECKS o COMMIT | Completar el formato. |
| 16 | `GUIDE.md:64` y `REFERENCE.md:31`: `cloz-await` como paso estándar | `await.sh:7-9`: con `CLOZ_PUSH=1` (clozpi) se niega. La skill dice "termina el turno" | Indicar que `await` es solo el modo de respaldo. |
| 17 | `GUIDE.md:127` y `README.md:55-65`: lista de skills sin `cloz-dream` | `skills/cloz-dream` existe | Añadirla. |
| 18 | `README.md:74` y `GUIDE.md:~150`: `cloz-decide new\|list\|show\|answer\|sweep` | Existen además `pending`, `score` y `mark` (`decide.sh:109,135,136`) | Añadirlos. |
| 19 | `ORCHESTRATE-REF.md` / skill: `cloz-start` "env, tools, profiles, tickets…" | `start.sh` también muestra dream, timers e higiene git | Alinear con `REFERENCE.md:46`. |
| 20 | `AGENTS.md:2`: busca en `extensions/` | La ruta real es `pi/extensions/` | Corregir. |
| 21 | `pi/README.md` (tabla de extensiones): solo footer, usage, guard, profiles, vim | También existen `crew-inbox`, `worker-mailbox`, `steer-command`, `herdr-blocked`, `skill-add`, `skill-inline`, `truncate-bash` y `benign-exit` | Añadir la lista completa. |
| 22 | `pi/VENDORED.md:~25`: ejemplo con `lib/vendor/gentle-pi/vim-editor-adapter.ts` | Ese fichero no existe en `lib/vendor/gentle-pi/` | Cambiar el ejemplo por un fichero real. |
| 23 | `skills/cloz-tutorial/LESSONS.md` (lección 2): "tickets de `/to-tickets`" y la regla omite spec y aprobación | Comando real: `cloz-tickets` | Cambiar el nombre y añadir la regla de `.approved`. |
| 24 | `GUIDE.md:127`: skills "≤13 líneas". `memory/rules-preferences.md:3`: "máximo 10 líneas" | Dos números distintos para lo mismo. No medí las líneas de cada skill | Unificar el criterio. |
| 25 | `GUIDE.md:286`: `journal.md`, "ningún script lo escribe" | Confirmado: solo lo lee `start.sh:10` | Eliminar la lectura o crear el escritor. |

`crew-inbox.ts` coincide con su comentario de cabecera. El ROADMAP #11 describe bien el latido.

---

## 4. HUECOS (sin documentar)

**Scripts**
- Sin ninguna mención en docs, README ni skills: `budget-watch.sh`, `export.sh`/`import.sh` (`cloz-export` y `cloz-import`) y `agent-state.sh` como comando. `place.sh` no se nombra, aunque `GUIDE.md` sí describe su comportamiento (workspace y pestañas).
- Solo en un sitio:
  - `heartbeat.sh` → `ROADMAP.md:24` (nada en README, GUIDE ni REFERENCE).
  - `pref.sh` → `skills/cloz-orchestrate/SKILL.md:14`.
  - `startup-bench.sh` → `REFERENCE.md:27`.
  - `dream.sh` → `DREAMING.md` (no está en las tablas de comandos de README, GUIDE ni REFERENCE).
- Fuera de la tabla de comandos del README, aunque documentados en otros docs: `cloz-wt`, `cloz-finish`, `cloz-web`, `cloz-panel`/`dashboard`, `cloz-claude-dirs`.

**Funciones recientes**
- `heartbeat.sh`:
  - qué hace;
  - `CLOZ_SILENT_MIN` y `CLOZ_PING_MAX`;
  - el estado en `$CLOZ_DIR/heartbeat/<id>`;
  - qué cuenta como señal;
  - que los pings van al worker y solo la decisión llega al orquestador;
  - que solo corre con el orquestador abierto o con el timer.
- `deploy/cloz-heartbeat@.{service,timer}`: solo están en `ROADMAP.md:24`. Falta la instalación por proyecto y que `bootstrap.sh` crea el enlace `cloz-heartbeat`.
- `decide.sh --why/--example`: solo en la skill `worker-report` y en la cabecera del script. Falta documentar el stale sweep (`stale`, `stale_reason`) y el formato de lotes de `pending --json`.

**Otras funciones sin doc**
- Revisor automático y `CLOZ_AUTO_REVIEW` (solo `ROADMAP.md:21`).
- Puerta `.approved`.
- Perfil `DENY`.
- `CLOZ_MODEL_SWITCH`, `CLOZ_MODEL_THINK`, `CLOZ_MODEL_ROUTINE` y el comando `/model-switch` (solo en el comentario de `crew-inbox.ts`).
- `spawn --workspace`: solo en `ORCHESTRATE-REF.md`.

---

## 5. TOP 10 arreglos de doc, por valor

1. **Documentar el heartbeat** en `GUIDE.md` §5 y `REFERENCE.md`: script, variables, señal, límites, sin orquestador, timer. Es el hueco más nuevo y el menos cubierto.
2. **Actualizar `decide.sh` en `REFERENCE.md` y `GUIDE.md`**: `--why/--example`, stale sweep, lotes, pregunta `stale`, `pending`, `score`, `mark`, `--no-sweep`. Quitar el "Known gap" (`GUIDE.md:166`).
3. **Corregir `TUTORIAL.md` §3.2**: el sandbox a mano falla por `spec.md` y `.approved`. Es el primer contacto del usuario.
4. **Documentar el 5.º requisito del gate** (`.approved` / `cloz-phase`) en `GUIDE.md:112` y `GATES.md:9`.
5. **README**: añadir los 9 perfiles, `cloz-dream`, `cloz-heartbeat`, `cloz-wt`, `cloz-web`/`cloz-panel`, `cloz-pref` y `cloz-export`/`cloz-import` a las tablas.
6. **Arreglar `DREAMING.md`**: timer 6 h/12 h, estado de instalación, estado de `memory/` y de `INDEX.md`.
7. **Banner de "histórico" en `rgpb-vs-cloz.md`** (§3 y §4 desfasados) o actualizar sus estados. Es lo que más confunde al estudiar.
8. **`GUIDE.md`**: quitar la nota de `tidy` (línea 54); añadir `DENY`/`PACKAGES` (línea 33); añadir la exención de `explore`; aclarar que `cloz-await` es solo respaldo.
9. **Documentar el revisor automático** (`finish.sh:51-60`) y las variables de modelo por fase de `crew-inbox.ts`.
10. **Limpieza menor**: enlace de `REFERENCE.md:3`, ruta de `AGENTS.md:2`, ejemplo de `VENDORED.md`, tabla de extensiones de `pi/README.md`, "≤13/≤10 líneas", archivar `handoff-memory-design.md`, y `journal.md` (dar escritor o quitar la lectura en `start.sh:10`).

**No comprobé:** si `bootstrap.sh` crea realmente el enlace `cloz-heartbeat` (por el glob de la línea 20 debería); si el timer de dream está instalado; el contenido de `tests/`, `dashboard/` y las skills spec, tickets, implement, handoff, triage, wayfinder y grill-to-learn; ni cuántas líneas tiene cada skill.