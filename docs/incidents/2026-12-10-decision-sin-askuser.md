# Incidente: decisión de dirección resuelta en prosa/NOTES en vez de pasar por ask_user_question

Contexto: migración al SDK (orquestador en `services/home`, skill `cloz-orchestrate`). Worker `t10-base-tests` (perfil `explore`, skill `diagnosing-bugs`) confirmó que 2 tests de Seshat fallan en la base `epic/web-1.0` (commit culpable `15925ae1`).

Observado:
- El reporte de t10 decía en NOTES: "Cada fallo exige elegir dirección (test o código); el issue lo recoge". Es una decisión de producto/código con dos direcciones (corregir el test o corregir el código del commit), no un hecho.
- El worker no usó `cloz-decide new` (ver `skills/cloz-worker-report/SKILL.md`, línea de "Need a human decision?"): dejó la decisión escrita en el texto del issue de GitLab #171.
- Además etiquetó el issue `ready-for-agent`, lo que lo declara resoluble por un agente sin decisión humana. Debería ser `ready-for-human` hasta decidir.
- El orquestador lo resumió al humano en prosa ("cada uno exige decidir...") como lista de opciones, sin lanzar `ask_user_question` en ese turno. El humano lo detectó y lo pidió explícitamente.

Regla incumplida: `AGENTS.md` "Human decisions: never ask the human in prose" y `cloz-orchestrate` paso 1 (batch de decisiones en UN `ask_user_question`).

Causa probable (NO confirmada): el prompt del ticket de t10 decía "no modifiques código" y pedía solo confirmar y abrir issue; nada mencionaba que, si aparece una decisión, debe ir por `cloz-decide`. Los perfiles `explore`/`diagnosing-bugs` no recuerdan la regla.

Ideas:
1. Todo hallazgo del tipo "hay que elegir entre A y B" = `cloz-decide new` (con `--opt` y `--rec`), nunca solo NOTES ni solo issue.
2. Un issue con decisión abierta se etiqueta `ready-for-human` (o `needs-info`), no `ready-for-agent`. Valorar un check en `cloz-worker-report`.
3. `cloz-orchestrate`: tras cada `cloz-await`, si el reporte contiene "elegir", "decidir", "opción" o "depende", tratarlo como decisión pendiente y lanzar `ask_user_question` en ese mismo turno aunque `cloz-decide list` esté vacío.
4. Plantilla de ticket para workers: línea fija "Si hay una decisión de dirección: `cloz-decide new`, STATUS BLOCKED".

No verificado: si algún script de `scripts/` ya detecta estas palabras en los reportes (solo busqué en las skills).
