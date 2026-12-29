# Encargo 1, informe de Cloz

> Guardado tal como se entregó (2026-12-29), **con errores**. No usar sin leer esto.
>
> - **Falso:** que el banco no incluye revisión (`bench/review.sh`).
> - **Falso:** que Cloz no tiene mensajes entre agentes (`scripts/send.sh`, `pi/extensions/worker-mailbox.ts`).
> - **Exagerado:** que no tiene tareas programadas: hay timers de systemd (`scripts/heartbeat.sh`, `scripts/dream.sh`).
> - «Recupera casi toda la ventaja»: es «la mayor parte», y en tareas difíciles.
> - «Copiar 2» omite que `skills/cloz-implement/SKILL.md` ya pide pruebas y revisión.
>
> Contexto: [orquestación multiagente](../orquestacion-multiagente.md).


USD sin impuestos. De cada sistema recojo lo que declara, no resultados medidos. Rutas de `/home/cesar/cloz-crew`.

## 1. Ocho sistemas

| Sistema | Qué ofrece | Coste | Licencia |
|---|---|---|---|
| Claude Code, *agent teams* | Líder, mensajes y tareas compartidas; experimental ([doc](https://code.claude.com/docs/en/agent-teams)) | Pro 20/mes, Max 100, Ultra 200 ([precios](https://claude.com/pricing)) | [Propietaria](https://raw.githubusercontent.com/anthropics/claude-code/main/LICENSE.md) |
| Codex | Subagentes en paralelo ([doc](https://learn.chatgpt.com/docs/agent-configuration/subagents)) | Plus 20/mes ([tercero](https://unyou-data.com/ai-coding/openai-codex/)); Pro desde 100 ([OpenAI](https://community.openai.com/t/introducing-new-100-month-pro-tier/1378752)) | CLI [Apache-2.0](https://raw.githubusercontent.com/openai/codex/main/LICENSE) |
| GitHub Copilot en la nube | Sesiones en *sandbox* sobre PR ([doc](https://docs.github.com/en/copilot/how-tos/use-copilot-agents/cloud-agent/use-cloud-agent-on-github)) | Pro 10, Pro+ 39, Max 100 ([planes](https://github.com/features/copilot/plans)) | No encontré licencia abierta |
| Cursor / Grok Build | VM por agente, PR, arranque desde Slack o API ([doc](https://cursor.com/docs/cloud-agent)) | Nube desde 30/mes ([precios](https://grok.com/pricing)) | No encontré licencia abierta |
| Gas Town | Coordinador, estado en git, vigilantes, cola de integración ([README](https://github.com/gastownhall/gastown)) | No publica precio; modelos aparte | [MIT](https://raw.githubusercontent.com/gastownhall/gastown/main/LICENSE) |
| Paperclip | Tareas, organigrama, presupuestos, aprobaciones ([README](https://github.com/paperclipai/paperclip)) | Autoalojable; sin precio de nube encontrado | [MIT](https://raw.githubusercontent.com/paperclipai/paperclip/master/LICENSE) |
| Conductor | Agentes en Mac y nube ([web](https://www.conductor.build/)) | Antes: Pro 50, Teams 60/usuario ([archivo](https://web.archive.org/web/20261030102445/https://www.conductor.build/pricing)); [hoy](https://www.conductor.build/pricing) no muestra planes | [Propietaria](https://www.conductor.build/terms) |
| Claude Squad | tmux y un *worktree* por tarea ([README](https://github.com/smtg-ai/claude-squad)) | No publica precio; modelos aparte | [AGPL-3.0](https://raw.githubusercontent.com/smtg-ai/claude-squad/main/LICENSE.md) |

Continuidad: Conductor [anunció su paso a Meta y su cierre](https://www.conductor.build/changelog/0.93.0-conductor-is-joining-meta) y luego [revirtió el cierre](https://www.conductor.build/changelog/0.94.2-conductor-is-back).

## 2. Diferencias

**Ellos sí, Cloz no:**
- Comprobaciones antes de integrar: [Gas Town](https://github.com/gastownhall/gastown) las ejecuta en su cola; [Claude](https://code.claude.com/docs/en/agent-teams) permite *hooks* que impiden cerrar una tarea. Cloz exige una línea de evidencia, pero sus puertas no repiten las pruebas (`docs/GATES.md`).
- Nube gestionada ([Cursor](https://cursor.com/docs/cloud-agent), [Conductor](https://www.conductor.build/docs/cloud/faq)); Cloz usa máquina propia, contenedor o SSH (`README.md`).
- Mensajes y autoasignación entre agentes ([Claude](https://code.claude.com/docs/en/agent-teams)).
- Cron, webhooks y topes de gasto por agente ([Paperclip](https://github.com/paperclipai/paperclip)). Cloz registra coste (`scripts/usage-log.sh`), pero frena por % del plan (`scripts/budget.sh`).

**Cloz sí, y no lo encontré igual en ellos** (revisión no exhaustiva):
- Puerta de tiquets: el flujo completo exige especificación y aprobación humana (`scripts/ticket-check.sh`). El camino pequeño, de un tiquet, las omite, y `CLOZ_ANY_TICKET=1` salta la puerta (`docs/GATES.md`). En Claude, el plan de un compañero se [aprueba solo por defecto](https://code.claude.com/docs/en/agent-teams).
- Revisión antes de fusionar, un arreglo automático y después decisión humana (`scripts/lib/finish.mts`). Puede desactivarse con `**Review:** no`, `AUTO_REVIEW=0` o `CLOZ_AUTO_REVIEW=0`, con salvedades (`docs/GATES.md`). [Paperclip](https://github.com/paperclipai/paperclip) también tiene etapas de revisión.
- Bandeja de decisiones con urgencia y caducidad (`scripts/decide.sh`).
- Freno y cola por cuota de 5 h y 7 días (`scripts/budget.sh`, `scripts/queue.sh`); depende de un dato no documentado de Anthropic (`README.md`).
- Bloqueo de credenciales en el *diff*, con exclusiones (`docs/GATES.md`).

## 3. Varios agentes frente a uno

**Más agentes no garantizan más éxito y suelen costar más.** Salvo indicación, son *preprints* sobre bancos de pruebas.

**Medido en programación:**
- [Construcción de repositorios con Codex](https://arxiv.org/html/2611.33893): en tareas al azar, +1–5 puntos de tests ocultos a 2,6–3,8 veces el coste; a igual coste no ganan. En ejecuciones largas (tres tareas difíciles elegidas), el equipo va por delante a igual tiempo; a igual coste empieza delante el agente solo y el equipo suele adelantarlo tarde, salvo si rompe el código. Con GPT-5.6 Sol, pedir al agente solo que sondee el programa de referencia recupera casi toda la ventaja.
- [CAID](https://arxiv.org/html/2603.21489v2): hasta +25,6 puntos en PaperBench y +14,7 en Commit0, con MiniMax 2.5; con Sonnet 4.5, unos +6. Cuesta más y apenas reduce el tiempo.
- [CooperBench](https://arxiv.org/html/2601.13295v2): dos agentes cooperando logran un 30 % menos de éxito medio que uno haciendo ambas funciones; con GPT-5 y Sonnet 4.5, cerca de un 50 % menos.
- [Comparación controlada](https://arxiv.org/abs/2612.28759), también con tareas no de código: con Sonnet 5 y Gemini 3.8 Flash, un agente optimizado iguala o supera a los equipos, normalmente más barato. Con modelos anteriores o más débiles a veces gana el equipo.
- [Revisión cruzada](https://arxiv.org/html/2607.21656v1) (116 problemas competitivos, revisor sin ejecutar pruebas): Claude revisando a Codex sube de 71,6 % a 89,7 %; al revés baja de 91,4 % a 82,8 %; Claude revisándose no cambia. Cuesta más tiempo y dinero.

**Fuera de programación:**
- [260 configuraciones](https://www.nature.com/articles/s42256-026-01268-y) (revisado por pares, incluye algún banco de código): de +80,8 % en análisis financiero a −70 % en planificación secuencial.
- [13 procedimientos empresariales](https://arxiv.org/abs/2611.12953): coordinar (equipos o *skills*) gasta 1,4–4,7 veces los tokens y tarda 2,6–5,8 veces más; un equipo rediseñado sí gana (75,6 % frente a 67,4 %).
- [Modelo de 7B](https://arxiv.org/abs/2609.04217): equipo 0,769, agente 0,754, sin diferencia significativa; el equipo usó 1,8 veces más llamadas al evaluar.

**Promoción u opinión de fabricante:**
- [Anthropic](https://www.anthropic.com/engineering/multi-agent-research-system) declara +90,2 % en una evaluación interna de investigación, gastando unas 15 veces los tokens de un chat (no de un agente). Su «90 % menos tiempo» compara paralelo con secuencial.
- [Cursor](https://cursor.com/blog/scaling-agents) muestra cientos de agentes y más de un millón de líneas, sin comparar con uno.
- [«3–5 compañeros»](https://code.claude.com/docs/en/agent-teams) es una guía, no una medición.

No encontré estudios de un flujo como Cloz, ni mediciones de tiempo humano, defectos tras integrar o cuotas de suscripción.

## 4. Qué copiar y qué ignorar (recomendación)

**Copiar:**
1. **Que la puerta ejecute las pruebas antes de fusionar**, como la cola de [Gas Town](https://github.com/gastownhall/gastown). Una evidencia escrita por el agente no demuestra que pasen.
2. **Verificación explícita en la instrucción del trabajador**: contra qué comprobar antes de terminar. El [estudio](https://arxiv.org/html/2611.33893) lo midió solo con un programa de referencia y depende del modelo; probadlo en `bench/run.sh`.
3. **Tope de coste por tiquet o función**, inspirado en [Paperclip](https://github.com/paperclipai/paperclip). El coste ya se registra (`scripts/lib/usage.mts`); falta que frene.

**Ignorar:**
1. **Enjambres de decenas o cientos** ([Gas Town](https://github.com/gastownhall/gastown), [Cursor](https://cursor.com/blog/scaling-agents)): no aportan comparación con un agente.
2. **Conversación libre entre agentes**: [CooperBench](https://arxiv.org/html/2601.13295v2) observa mensajes vagos o tardíos. Mejor tiquets independientes.
3. **Organigramas y más roles por defecto** ([Paperclip](https://github.com/paperclipai/paperclip)): no encontré prueba de que mejoren el código, y coordinar [puede costar mucho para ganar poco](https://arxiv.org/abs/2611.12953).

**Antes de ampliar nada**, comparad en tiquets propios un agente, con y sin revisión, y varios: éxito, coste, tiempo y minutos humanos. Hay base (`bench/run.sh`, `scripts/score.py`), aunque el banco no incluye revisión. Importa porque implementador y revisor usan hoy el mismo modelo (`profiles/implement.conf`, `profiles/review.conf`).
