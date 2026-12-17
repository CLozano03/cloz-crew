# Incidente: re-spawn del mismo ticket id sale con exit 1 ("did not become idle in 60s") y no envía el prompt

Contexto: orquestador en `~/tpf/projects/services/home`, feature `cuenta-idioma-apps`. Tras un BLOCKED por merge conflict (03, 04) y un arreglo de docs (02) se re-lanzó `cloz-spawn <profile> <skill> <id> <ticket>` con el MISMO id.

Observado (4 veces: docs-02, implement-03, implement-04, implement-05; el 4º, tras un cloz-send previo no entregado: «has no live mailbox», agent_not_found):
- `cloz-spawn` salió con exit 1: `worker <id> (agent <name>) did not become idle in 60s. start output: ...`.
- El `start output` mostraba `"agent_status":"done"` y `completion_seq` antiguo: el agente `docs-02`/`implement-03` ya existía de la ejecución anterior con ese nombre.
- scripts/spawn.sh:98 (`herdr agent wait ... --until idle --timeout 60000 || exit 1`) falló, así que scripts/spawn.sh:99 (`herdr agent prompt`, el que manda el ticket) NO se ejecutó.
- El worker solo trabajó porque se le envió después un `cloz-send` (steer) con instrucciones; sin él, nadie hacía nada y el orquestador esperaba un informe que no iba a llegar (el humano tuvo que avisar: "no hay nadie trabajando").
- Los primeros spawns (ids nuevos) salieron con exit 0.

Causa probable (NO confirmada): el nombre de agente se deriva de `<role>-<id>`; si existe un agente previo con ese nombre en estado `done`, `herdr agent wait --until idle` nunca ve la transición a idle. No se comprobó en herdr.

Ideas:
1. En spawn.sh, si el agente ya existe, cerrarlo/reiniciarlo antes de `agent start`, o sufijar el nombre (`implement-03-r2`).
2. Aceptar `done` además de `idle` en el wait de la línea 98.
3. Si el wait falla, enviar igualmente el prompt, o no salir con 0/1 ambiguo: decir "worker arrancado pero sin prompt".
4. Re-spawn tras BLOCKED por merge conflict debería ser un modo soportado (`cloz-spawn --retry <id>`), no un spawn nuevo.
5. Un skill/convención para que el orquestador reporte estos fallos aquí (ver abajo).

Impacto: cada vez el orquestador creyó que había un worker con ticket; sin steer manual no habría trabajado. El falso `FAILED` de `bg_run` además induce a pensar que el worker falló.
