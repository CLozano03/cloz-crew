# Lessons

Used by `SKILL.md`. Per lesson: what to run, what each output line means (say it in your own words), the rule, and a variant for `Otro ejemplo`. Outputs were checked against the real scripts in the sandbox. Menu to offer at the end of each lesson is defined in SKILL.md.

| # | Lesson | Tag |
|---|---|---|
| 1 | Roles y estado | `roles` |
| 2 | La puerta de tickets | `gate` |
| 3 | El resumen de 3 líneas | `status` |
| 4 | Decisiones | `decisions` |
| 5 | Leer una situación mixta | `read` |
| 6 | Presupuesto, cola y el flujo real | `budget` |

## 1. Roles y estado
- Say: tú hablas con un orquestador; él reparte tickets a workers (una skill + un ticket cada uno); cada worker deja un reporte.
- Run: `cloz-tutorial run 'ls .scratch/demo/issues'` → 3 tickets. Explain: archivos que un extraño podría ejecutar solos.
- Run: `cloz-tutorial scenario done 01`, then `cloz-tutorial run 'git status --short; echo $CLOZ_HOME; ls $CLOZ_HOME'` → `?? .scratch/` and a `repo-<hash>` folder. Explain: el reporte del worker 01 existe, pero NO está en el repo; vive en `$CLOZ_HOME` (en real `~/.local/state/cloz`). Tu árbol de trabajo solo ve los tickets.
- Rule: el estado vive fuera del repo; un worker recibe una skill y una ruta de ticket, nada más.
- Variant: `scenario fail 02` and look again at the same folder.
- End with `cloz-tutorial scenario reset`.

## 2. La puerta de tickets
- Say: un worker solo ejecuta tickets que vengan de `/to-tickets`.
- Run: `cloz-tutorial run 'cloz-ticket-check .scratch/demo/issues; echo código $?'` → `código 0`. Explain: los 3 tienen lo necesario.
- Run: `cloz-tutorial scenario bad-ticket` (adds `04-extra.md` without `Blocked by`), then the same check → `.scratch/demo/issues/04-extra.md: no 'Blocked by' line ...` and `código 6`. Explain: ese 6 es el mismo que `cloz-spawn` devuelve si el orquestador intenta lanzar un ticket inventado; el mensaje dice qué falta.
- Run `cloz-tutorial scenario fix-ticket`.
- Rule: un ticket válido es `.scratch/<feature>/issues/NN-*.md` con `Blocked by` y al menos un `- [ ]`. Valida la forma, no la calidad. Excepción deliberada: `CLOZ_ANY_TICKET=1`.
- Variant: a ticket outside `.scratch` (`cloz-tutorial run 'echo "# x" > loose.md; cloz-ticket-check loose.md'`).

## 3. El resumen de 3 líneas
- Say: es lo único que el orquestador te muestra del estado, calculado por un script, no escrito por el modelo.
- Run (after `scenario reset`): `cloz-tutorial run cloz-status` → `Estado: 0/3 listos · 2 esperando (02, 03)` / `Siguiente: lanzar 01 (cloz-spawn)`. Explain: Estado = terminados sobre total y qué pasa con el resto; 02 y 03 esperan sus bloqueos; Siguiente = lo que hará el orquestador.
- Run `scenario done 01` + status → `1/3 listos · 1 esperando (03)`, `lanzar 02`. Explain: 02 se libera; 03 depende de 01 **y** 02.
- Run `scenario fail 02` + status → `Necesito de ti: fallidos 02`. Explain: esa línea solo aparece cuando te toca actuar.
- Run `cloz-tutorial run 'cloz-status --detail'` → una línea por ticket con estado, worker y bloqueos. Mention `--json` (para programas) and `--changed` (no imprime si nada cambió).
- Rule: `Estado` cuenta, `Necesito de ti` solo si te toca, `Siguiente` es lo que viene.
- Variant: `scenario reset`, `done 01`, `done 02` and look at 03.

## 4. Decisiones
- Say: un worker que duda **no adivina ni te pregunta en el chat**: abre una decisión.
- Run `cloz-tutorial scenario decision` (prints the id), then `cloz-tutorial run 'cloz-decide list; cloz-status'` → `[now/decision] demo: ¿Login con email o con SSO?` and `1 decisión(es) abierta(s) (1 urgente)`. Explain: `now` = urgente; el resumen ya te la muestra.
- Run `cloz-tutorial run 'cloz-decide show <id>'`. Explain: título, contexto, opciones, recomendada (A) y qué pasa si se ignora.
- Show how it looks to the human: present it as a real `ask_user_question` (2 options, `A: email (Recommended)`); take their answer (or A if they just say "sigue") and run `cloz-tutorial run 'cloz-decide answer <id> "<choice>"'`, then `cloz-tutorial run 'cloz-decide show <id>' | tail -4`. Explain: la respuesta queda guardada y el worker recibe el aviso solo.
- Rule: los workers no hablan contigo; abren decisiones con opciones y una recomendada, y el orquestador te las muestra en un formulario.
- Variant: `cloz-tutorial run 'cloz-decide new --from demo --title "¿Postgres o SQLite?" --opt "A: pg" --opt "B: sqlite" --rec A --urgency whenever'` and compare urgency in `cloz-decide list`.

## 5. Leer una situación mixta
- Setup: `scenario reset`, `done 01`, `fail 02`, `decision`; run `cloz-status`.
- Explain line by line: 1 listo, 1 fallido, 1 esperando; hay una decisión urgente y un fallo; "nada que lanzar" porque 03 sigue bloqueado por 02.
- Say: qué hace cada parte: la decisión urgente la resuelves tú (formulario); el FAIL lo reintenta el orquestador con una pista; el 03 espera.
- Rule: primero lo urgente que solo tú puedes resolver.
- Variant: `scenario reset`, `fail 01` and read the summary.

## 6. Presupuesto, cola y el flujo real
- Run `cloz-tutorial run 'cloz-queue list'` → `queue empty`. Explain: si el presupuesto del plan está alto, `cloz-spawn` no falla ni pierde nada: pone el worker en cola (código 4) y el orquestador te pregunta si esperar, subir el límite en `~/.config/cloz/budget.conf` o hacerlo directo. Con un orquestador abierto sale sola cuando hay hueco (a mano: `cloz-spawn --drain`). Tras reiniciar: `cloz-start`.
- Explain (sin ejecutar) el flujo real: `/skill:cloz-orchestrate "idea"` → `/skill:cloz-plan` (grill → spec → tickets → check) → spawn → resumen de 3 líneas → formularios → `/code-review`. Dentro de herdr, con clozpi.
- Rule: nunca se pierde un worker por presupuesto; tú decides.
- Variant: `cloz-tutorial run 'cloz-decide list --all'`.

## Optional quiz (only on request)
One form, 3 questions; correct option first here, shuffle when building it.

| Question | Options | Tag if missed |
|---|---|---|
| ¿Qué recibe un worker? | una skill y la ruta de un ticket / el spec pegado entero / todo el historial del orquestador | `roles` |
| Un worker duda entre A y B | abre una decisión (`cloz-decide new`) / escribe en NOTES / elige la más barata | `decisions` |
| `cloz-spawn` con un ticket inventado a mano | sale con 6 / lanza igual / se encola | `gate` |

Recap: one line per missed tag (the rule from its lesson). Nothing missed → say so and stop.
