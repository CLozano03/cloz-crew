# Incidente: cloz-spawn docs-05-global-bar murió sin reporte

Contexto: orquestador en platform-packages lanzó 6 workers seguidos (`cloz-spawn implement cognitive-doc-design docs-0N-... ticket`) en el mismo tab `cloz-workers`.

Observado:
- Los 4 primeros y el 6º arrancaron (panes w1N:p1F,p1G,p1H,p1J,p1M).
- El 5º (docs-05-global-bar): `herdr agent wait` → `agent_not_found`; luego `agent_pane_not_found: pane w1N:p1K not found`. Salió con exit 1 tras "did not become idle in 60s"; el trap cerró el pane y no hubo inbox. `crew-inbox` lo notificó como "died without a report".
- Primer intento previo (skill inexistente `tdd-none`) falló limpio antes de crear panes (no relacionado).

Causa probable (NO confirmada): `cloz-spawn` hace `herdr pane split <last> --direction down` en cada spawn; con 4-5 splits el tab tiene panes de ~16 filas (viewport_rows 16-17) y el 5º pane desapareció/murió antes de que `agent start` lo registrara. Carrera de spawns secuenciales rápidos sobre el mismo tab, o pane demasiado pequeño para pi. No hay logs del pane (se cerró).

Ideas:
1. Reintentar el spawn funciona (fallo de arranque, no del ticket).
2. cloz-spawn: reintentar 1 vez si `agent_pane_not_found`; mensaje distinto de "did not become idle".
3. Limitar panes por tab (p. ej. 4) y abrir otro tab `cloz-workers-2`.
4. Guardar el `start_out` en $CLOZ_DIR para diagnóstico.
5. Bug menor: `cloz-spawn --help` → `$2: unbound variable`.
