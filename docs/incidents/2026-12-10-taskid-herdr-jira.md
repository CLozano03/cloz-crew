# Incidente: task-id con basename de ticket rompe herdr; Jira sin seguimiento

Reportado desde la sesión `cloz-orchestrate` en platform-packages (feature `app-roles-push`).

Observado (y causa, verificada en `scripts/`):
1. `cloz-spawn` con task-id `01-adapter-...` fallaba: herdr exige nombres de agente `[a-z][a-z0-9_-]{0,31}` y `spawn.sh` pasaba el task-id tal cual a `herdr agent start`. Workaround del orquestador: `t01`, `t03`.
2. Consecuencia: `jira.sh` busca por basename del ticket (`jira.tsv` clave = basename). Con `tNN` ni `move start` (spawn), ni `move review` (finish) ni comentarios encontraban la clave y salían en silencio (`[ -n "$k" ] || exit 0`). Todo quedó en "Tareas por hacer".
3. `jira sync` no dejaba constancia del sprint: `sprint add` solo avisaba si fallaba y se llamaba únicamente al crear.
4. `cloz-status` sin argumento con varias features salía con error; `cloz-ticket-check` sin ruta imprimía el uso.
(Punto del formulario: ver `2026-12-10-askuser-ilegible.md`.)

Arreglo:
- `scripts/lib/names.sh` `agent_name`: deriva el nombre de agente (prefijo `t`, saneado, truncado a 32 con checksum, idempotente). `spawn.sh`, `await.sh`, `send.sh`, `decide.sh`, `status.sh`, `lib.sh` y `crew-inbox.ts` lo usan solo hacia herdr; el task-id sigue siendo la clave de todo el estado. `spawn.sh` guarda `agents/<id>`.
- `jira.sh`: alias `NN`/`tNN` resuelven al ticket `NN-*`; `sync` imprime `(sprint N)` o `(no sprint: motivo)`, guarda `sprint:<id>` y reintenta los que no lo tengan.
- `lib.sh` `current_issues_dir`: feature por defecto (`CLOZ_FEATURE` > única > más reciente, aviso por stderr) para `cloz-status` y `cloz-ticket-check`; ambos aceptan también un nombre de feature.
- Tests: `tests/spawn-name.test.sh` (herdr stub que valida nombres), `tests/names-jira.test.sh` (jira stub).

No verificado: contra un Jira real (solo hay stub) ni contra un herdr real (el stub imita su regla de nombres). Pendiente de comprobar con un spawn real en platform-packages.

## Secuela: worker vivo declarado muerto (03-decide-escalation-log, proyecto cloz-crew, 22:35)

Observado: `cloz-await`/crew-inbox imprimió "03-decide-escalation-log: agent gone, no report" y `NOTIFY HUMAN ... died without a report` un segundo después de arrancar el worker. Evidencia: `steer/t03-decide-escalation-log/` se creó a las 22:35:24 (el worker arrancó con el nombre derivado) y `panes/` y `agents/` se vaciaron a las 22:35:25 (lo hace `finish --dead`); no hay sesión de worker en `~/.cloz-pi/agent/sessions`.

Causa (dos fallos que se suman):
1. **Versión cruzada**: el orquestador era una sesión clozpi abierta ANTES del commit `663a5c1`. Los scripts se leen en cada llamada (ya con nombres derivados), pero la extensión `crew-inbox.ts` quedó en memoria y comprobaba `herdr agent get <task-id>` con el id crudo, que herdr nunca conoce → "muerto" en el primer tick.
2. **Carrera previa**: `spawn.sh` escribe `panes/<id>` antes de que exista el agente y el arranque puede tardar hasta 60 s; cualquier tick en esa ventana ya podía dar un falso "muerto" (ventana estrecha con ids cortos, no se notaba).
Además: `close_worker_pane` abortaba el script bajo `set -e` si `herdr pane close` fallaba (pane ya cerrado), perdiendo el aviso.

Arreglo (en el script compartido, así protege también a sesiones antiguas): `lib.sh worker_gone` solo da por muerto a un worker si herdr no lo conoce **por el nombre derivado** y su `panes/<id>` tiene más de `CLOZ_DEAD_GRACE` s (90 por defecto). `finish.sh --dead` y `status.sh` lo usan; `close_worker_pane` ya no aborta. Tests en `tests/finish.test.sh`.

Qué hacer con el worker perdido: su pane se cerró, así que el ticket no se ejecutó. Reintentar con `cloz-spawn` (opción `retry`). Reiniciar antes el orquestador para cargar el `crew-inbox.ts` nuevo.
