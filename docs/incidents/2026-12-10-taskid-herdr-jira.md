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
