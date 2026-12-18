# Dreaming: memoria de agentes que aprende entre sesiones

Exploración de la charla de Lamis Mukta (Anthropic), *"Learning while you sleep: Beyond memory to dreaming"*, AI Native DevCon, junio 2026. Léela antes de diseñar cualquier flujo de memoria o aprendizaje continuo en cloz-crew.

- Fuente: https://www.youtube.com/watch?v=tTcxVv8HHNw (transcripción en inglés bajada con `python3 -m yt_dlp --write-subs --sub-langs en-US`).
- Ante discrepancia gana el video. Esto es un resumen, no una cita.
- Base de conocimiento de TPF relacionada: `~/tpf/tpf-knowledge-base/` (`kb/domains/desarrollo/`). Allí: no lanzar subagentes sin petición expresa y no commitear sin petición.

## Ideas de la charla

1. **Empieza simple.** `CLAUDE.md`/`AGENTS.md` ya es muy efectivo. Si crece, pasa a skills (frontmatter siempre cargado, cuerpo bajo demanda).
2. **Memoria = sistema de archivos.** Markdown en directorios; el agente busca con `bash`/`grep`, sin tools especiales. Deja crecer la memoria pero mantén un índice. El agente decide cuándo escribir.
3. **Dos procesos en paralelo.**
   - *En banda:* el agente escribe memoria durante la sesión. Mejora en la siguiente sesión, pero compite con la tarea por contexto y no ve el panorama.
   - *Fuera de banda (dreaming):* un job aparte analiza muchas transcripciones, con presupuesto de tokens propio.
4. **Cómo es el dreaming.**
   - Orquestador lanza subagentes que analizan transcripciones, incluidas las llamadas a tools y metadatos, no solo el diálogo.
   - Busca patrones: tool que falla siempre, error repetido, preferencia de toda la organización.
   - Propone cambios a la memoria con las transcripciones de evidencia y la prevalencia del patrón.
   - Un humano acepta o rechaza cada cambio.
   - Se le puede orientar sobre qué es relevante para tu organización.
5. **Guardarraíles en producción.**
   - Versionado: quién, qué sesión lo originó, rollback.
   - Concurrencia: hash antes de editar y otro antes de escribir; si difieren, releer y reintentar.
   - Permisos: contexto de organización solo lectura; scratchpad del agente en escritura.
   - Portabilidad: API limpia.
   - Obsolescencia e inyección maliciosa: el dreaming también poda.
6. **Resultado.** Más acierto en la segunda ejecución y menos tokens (one-shot).
7. **Respuesta a "¿reinventamos las bases de datos?".** Sí, en parte: lo determinista (hash, versionado) va en el harness; la autonomía, en el agente.

## Plan para cloz-crew

1. Script que recoja transcripciones y reportes de workers (`cloz-worker-report`) en un directorio.
2. Subagente "dreamer" que detecte fallos repetidos y proponga diffs a `AGENTS.md` y skills, con evidencia.
3. Aprobación humana por `ask_user_question`; los cambios aceptados van a git (versionado y rollback gratis).

Estado: no verificado qué existe ya en `scripts/` o `skills/` de esto.
