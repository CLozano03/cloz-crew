# Incidente: `tidy` nunca ejecuta la fase 2 (el worker termina al quedar BLOCKED)

Reportado desde la sesión `cloz-orchestrate` en platform-packages (workers `tidy-surfaces` y `tidy-surfaces2`).

Observado:
1. `cloz-spawn tidy cloz-tidy <id>` hace el inventario, abre la aprobación (`cloz-decide new --type approval`) y reporta `STATUS: BLOCKED`. Ahí `cloz-tidy` dice «Stop».
2. El humano aprueba; el orquestador ejecuta `cloz-decide answer <id> "approve ..."` (salida `ok`). `answer` solo avisa al worker «si está vivo» (`cloz-send`).
3. El worker ya no existe (su reporte BLOCKED lo cierra: está en `done/`), así que la respuesta no llega a nadie. Resultado: ningún commit ni push tras dos intentos (`git log` sin cambios, árbol igual). Pasó igual con `tidy-surfaces` y `tidy-surfaces2`.

Causa probable: el diseño de dos fases de `cloz-tidy` supone un worker que sigue vivo esperando la respuesta, pero `BLOCKED` finaliza al worker. Además el skill espera que la respuesta diga «A» y el orquestador escribió «approve: ...» (ambigüedad, secundaria).

Arreglo propuesto (a elegir):
- Fase 2 como spawn nuevo: tras la aprobación, `cloz-spawn tidy cloz-tidy-apply <id>` con el plan aprobado (`$CLOZ_DIR/tidy-plan.md`) como entrada; no depende de un worker vivo.
- O que `cloz-decide answer` sobre un worker muerto relance automáticamente al perfil con la respuesta, o avise al orquestador de que nadie la recibió.
- Documentar en `cloz-orchestrate`: tras aprobar un plan de tidy, hacer el commit directamente o con un spawn de fase 2.

No verificado: no se leyó la sesión del worker; la causa sale de que `done/` contiene el id y de que el árbol no cambió.
