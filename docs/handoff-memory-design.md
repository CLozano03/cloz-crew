# Handoff: diseño de `memory/` para el dreaming

Lee primero `docs/DREAMING.md` y `docs/explore/dreaming-memoria-agentes.md` (resumen de la charla de Lamis Mukta). Código: `scripts/dream.sh`, `skills/cloz-dream/SKILL.md`, `tests/dream.test.sh`.

Ya hecho, sin commitear: `dream.sh run` headless, units en `deploy/`, `memory/INDEX.md` vacío, línea en `AGENTS.md`, `log.tsv`, lock.

Objetivo del humano: que el dreaming sea autónomo y se parezca al video, teniendo en cuenta todo lo aprendido.

## Tu tarea

Diseñar a fondo `memory/`. No implementes todavía: usa la skill `grilling` y `ask_user_question`.

1. Formato de entrada (frontmatter, sesión de origen, fecha, caducidad) y estructura del índice.
2. Cómo se carga: solo la línea de `AGENTS.md`, o un hook al arrancar. Coste de contexto.
3. Alcance: por proyecto (repo) o global del usuario (`~/.agents`). Hoy solo hay por proyecto.
4. Poda y obsolescencia. Inyección maliciosa: el contenido de las sesiones no es de confianza.
5. Guardarraíles del video sin hacer: hash antes y después de escribir, procedencia por entrada.
6. Cómo medir que mejora (menos errores repetidos).

## Entrega

- Actualiza `docs/DREAMING.md` con el diseño acordado.
- Propón tickets con `cloz-plan`.
- Verifica en el código antes de afirmar que algo falta (regla de `AGENTS.md`).

## Aviso

`run` solo se probó con un `pi` falso (`PI_CMD`). Nadie ha ejecutado aún un dream real. Coordina con el otro orquestador: `docs/DREAMING.md` y `scripts/dream.sh` están sin commitear.
