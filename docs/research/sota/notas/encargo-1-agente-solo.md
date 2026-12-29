# Encargo 1, informe del agente solo

> Guardado tal como se entregó (2026-12-29), **con errores**. No usar sin leer esto.
>
> - **Falso:** «Conductor, en retirada». El cierre [se revirtió](https://www.conductor.build/changelog/0.94.2-conductor-is-back).
> - «Recupera casi todo»: la fuente dice «la mayor parte» de la ventaja.
> - «Cazó 6 de 8»: omite que la cuenta en bruto era 6 de 14.
> - «Solo acortó claramente una de tres tareas»: medido solo con Claude Opus 5.5.
> - No recoge evidencia a favor de los equipos: [SMAT](https://arxiv.org/abs/2612.34628), [Agensh](https://arxiv.org/abs/2612.26966) (sin leer a fondo).
>
> Contexto: [orquestación multiagente](../orquestacion-multiagente.md).


**En corto:** no encontré pruebas de que repartir entre varios agentes gane por norma; suele costar más. Lo que más le falta a Cloz es ejecutar las pruebas en código antes de integrar.

Etiquetas: **[medido]** experimento con cifras; **[promo]** lo dice quien lo vende; **[opinión]** juicio mío.

## 1. Sistemas comparables

| Sistema | Qué ofrece | Precio | Licencia |
|---|---|---|---|
| Claude Code, equipos de agentes | Lista de tareas con dependencias, mensajes entre agentes, *hooks*; experimental ([doc](https://code.claude.com/docs/en/agent-teams)) | Con plan de pago: Pro 20 $/mes, Max 100, Ultra 200 ([precios](https://claude.com/pricing)) | Propietaria ([licencia](https://github.com/anthropics/claude-code/blob/main/LICENSE.md)) |
| Gas Town | Coordinador, estado en git, vigilantes, cola de integración con verificaciones; el desarrollo activo pasó a Gas City ([README](https://github.com/gastownhall/gastown)) | No encontré cuota; agentes aparte | MIT ([licencia](https://github.com/gastownhall/gastown/blob/main/LICENSE)) |
| OpenAI Symphony | Convierte tareas de un gestor en ejecuciones de Codex, con reintentos; vista previa ([README](https://github.com/openai/symphony), [especificación](https://github.com/openai/symphony/blob/main/SPEC.md)) | No encontré cuota; Codex aparte | Apache-2.0 ([README](https://github.com/openai/symphony)) |
| Agent Orchestrator | Escritorio y móvil; devuelve fallos de CI y comentarios al agente ([README](https://github.com/AgentWrapper/agent-orchestrator)) | Local gratis; nube 20, 40 o 100 $/mes, o a medida ([precios](https://orchestrator.inc)) | Apache-2.0 ([licencia](https://github.com/AgentWrapper/agent-orchestrator/blob/main/LICENSE)) |
| cezar | Flujos con comprobaciones y reintento, varios agentes, coste visible, web ([README](https://github.com/open-mercato/cezar)) | Gratis, con tus cuentas ([README](https://github.com/open-mercato/cezar)) | MIT ([README](https://github.com/open-mercato/cezar)) |
| Claude Squad | Terminal: una sesión tmux y un *worktree* por tarea ([README](https://github.com/smtg-ai/claude-squad)) | No encontré cuota | AGPL-3.0 ([README](https://github.com/smtg-ai/claude-squad)) |
| Vibe Kanban | Tablero y revisión de cambios ([README](https://github.com/BloopAI/vibe-kanban)). La empresa cerró; queda en manos de la comunidad ([anuncio](https://www.vibekanban.com/blog/shutdown)) | Suscripciones canceladas ([anuncio](https://www.vibekanban.com/blog/shutdown)) | Apache-2.0 ([licencia](https://github.com/BloopAI/vibe-kanban/blob/main/LICENSE)) |
| Conductor | App Mac. **En retirada** tras irse a Meta: nube apagada el 20-11; app local mantenida hasta principios de 2027 ([aviso](https://www.conductor.build/changelog/0.93.0-conductor-is-joining-meta)) | La app se declaraba gratuita ([FAQ](https://www.conductor.build/docs/faq)) | No encontré licencia abierta |

## 2. Diferencias

**Ellos hacen y Cloz no:**
- **Ejecutar verificaciones antes de integrar.** Gas Town prueba el lote y aísla el cambio que falla ([README](https://github.com/gastownhall/gastown)); cezar repite el paso si falla el comando ([README](https://github.com/open-mercato/cezar)). Cloz solo exige que el informe traiga `CHECKS`, `EVIDENCE` o `COMMIT`, y confía en un revisor (`docs/GATES.md`, `scripts/lib/finish.mts`).
- **Cerrar el ciclo del PR** con CI y comentarios ([Agent Orchestrator](https://github.com/AgentWrapper/agent-orchestrator)). En Cloz integras tú `feat/<feature>` (`README.md`).
- **Tomar trabajo solo de un gestor de tareas** ([Symphony](https://github.com/openai/symphony/blob/main/SPEC.md)). El Jira de Cloz refleja estados y no está probado contra un Jira real (`docs/GUIDE.md`).
- **Muchos agentes distintos** ([Agent Orchestrator](https://orchestrator.inc)). Cloz admite `pi` y `claude` (`docs/GUIDE.md`).
- **Contestar desde el móvil** ([Agent Orchestrator](https://orchestrator.inc)). Cloz avisa, pero sus webs son de solo lectura y locales (`docs/REFERENCE.md`, `docs/GUIDE.md`).

**Cloz hace y no vi en los README y documentos que leí** (no prueba que no exista):
- Puerta por porcentaje de cuota del plan, con cola (`scripts/lib/budget.mts`, `docs/GUIDE.md`). Los límites de concurrencia sí existen en [Gas Town](https://github.com/gastownhall/gastown) y [Symphony](https://github.com/openai/symphony/blob/main/SPEC.md).
- Buzón de decisiones con urgencia y caducidad que nunca decide lo de hoy (`scripts/decide.sh`, `docs/GUIDE.md`). Gas Town tiene escalado por gravedad ([README](https://github.com/gastownhall/gastown)).
- Especificación y tickets aprobados por una persona antes de lanzar (`scripts/ticket-check.sh`).
- Bloqueo de credenciales en el diff (`scripts/policy-check.sh`).
- Banco propio con regla estadística fijada de antemano (`bench/compare.py`).

## 3. Varios agentes frente a uno

Son artículos de arXiv; no comprobé que estén revisados por pares. Miden subagentes o flujos multiagente, no tickets con revisión como Cloz.

| Estudio | Éxito | Coste y tiempo |
|---|---|---|
| Construir repositorios ([Lyu](https://arxiv.org/abs/2611.33893)) **[medido]** | +1 a 5 puntos en tareas al azar; más en las difíciles | Hasta 3,8 veces el coste |
| 354 tareas, Codex, Claude Code y Kimi ([Li](https://arxiv.org/html/2610.10263v1)) **[medido]** | De −11,9 a +2,3 puntos en conjunto; hasta +14,3 en un banco de tareas largas | 1,41 a 3,31 veces los tokens; el tiempo medio sube en los tres agentes |
| Un agente optimizado contra varios ([Ruiz Luyten](https://arxiv.org/abs/2612.28759)) **[medido]** | Con los modelos nuevos probados, iguala o gana; con los viejos o débiles pueden ganar varios | Normalmente más barato (hasta 3 veces) y con hasta 3 veces menos latencia |
| 15 reparaciones de CI ([Solo or Spawn](https://arxiv.org/html/2612.41716)) **[medido]** | Cinco de ocho sistemas completan todo decidiendo solos | Depende: en un caso repartir baja de 855 a 387 s; pedir subagentes solo acortó claramente una de tres tareas |

- Lyu observa que parte de la mejora viene de comprobar más y de empezar con contexto limpio; una frase pidiendo comprobar recupera casi todo en un modelo concreto ([artículo](https://arxiv.org/abs/2611.33893)).
- Anthropic da +90,2 % en **investigación**, no en código, y dice que sus sistemas multiagente gastan unas 15 veces los tokens de un chat: **[medido por el proveedor]**, evaluación interna ([fuente](https://www.anthropic.com/engineering/multi-agent-research-system)).
- Según Anthropic, sus equipos de agentes usan unas 7 veces más tokens que una sesión normal cuando los compañeros van en modo plan ([doc](https://code.claude.com/docs/en/costs)).
- **[promo]** «Escala cómodamente a 20-30 agentes» (Gas Town): no encontré medición en su [README](https://github.com/gastownhall/gastown). Tampoco cifras de éxito frente a un agente en el de [cezar](https://github.com/open-mercato/cezar) ni en el de [Agent Orchestrator](https://github.com/AgentWrapper/agent-orchestrator).

**De Cloz** (`docs/research/sota/evaluacion-agentes.md`): su revisor cazó 6 de 8 «hecho» con fallo claro y no rechazó ninguno de los 4 buenos; en una tanda posterior rechazó 4 de 10 que fallaban las pruebas y 2 de 10 que las pasaban. El banco mide un trabajador solo, **no el orquestador**. Son muestras pequeñas: no se sabe si Cloz supera a un agente solo.

## 4. Recomendación [opinión]

**Copiar**
1. **Comando de pruebas por proyecto, ejecutado por `cloz-finish`** sobre el resultado fusionado, antes de darlo por bueno ([Gas Town](https://github.com/gastownhall/gastown), [cezar](https://github.com/open-mercato/cezar)). Cambia una declaración por un hecho. No sustituye al revisor: las pruebas no lo cubren todo.
2. **Tope de gasto por feature**, compartido entre sus trabajadores (cezar lo hace entre un agente y sus hijos, [README](https://github.com/open-mercato/cezar)). Repartir multiplica tokens, y la puerta de Cloz mira la ventana de uso, no cuánto lleva una feature (`docs/GUIDE.md`).
3. **Comparación «flujo completo contra un agente solo»** con los mismos tickets y el mismo presupuesto, el método de [Ruiz Luyten](https://arxiv.org/abs/2612.28759) y [Lyu](https://arxiv.org/abs/2611.33893). Extiende `bench/`. Si el flujo no gana, simplificarlo.

Haría primero la 1; la 3, antes de añadir cualquier pieza de coordinación.

**Ignorar**
1. **Enjambres de 20-30 agentes** ([Gas Town](https://github.com/gastownhall/gastown)): más gasto, sin mejora medida que yo encontrara; el límite de 4 de Cloz basta por ahora (`docs/GUIDE.md`).
2. **Equipos que conversan y delegan por defecto**: la propia documentación desaconseja usarlos en trabajo secuencial o sobre los mismos ficheros ([doc](https://code.claude.com/docs/en/agent-teams)), y los resultados medidos son irregulares ([Li](https://arxiv.org/html/2610.10263v1)). Repartir solo lo independiente.
3. **App de escritorio o móvil propia**: Agent Orchestrator ya la da gratis en local ([precios](https://orchestrator.inc)) y es mucho mantenimiento para una persona. Los avisos que ya tienes cubren lo urgente.

## Límites de este informe
- No instalé ni probé ningún sistema.
- De Lyu y Ruiz Luyten usé el resumen; de Li, resumen y pasajes sueltos.
- No revisé todo el código de Cloz; las ausencias salen de su documentación y búsquedas puntuales.
