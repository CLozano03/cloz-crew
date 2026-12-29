# Orquestación multiagente

Revisado: 2026-12-29. Preguntas: ¿cuándo gana un equipo a un agente solo? ¿Sirve Cloz para trabajo que no es código?

## Fuentes

Las leyeron workers `research`, sobre todo resúmenes y pasajes. Un revisor abrió las afirmaciones clave, no todas. Casi todo son *preprints*.

| Fuente | Tipo | Qué aporta |
|---|---|---|
| [Construir repositorios con Codex](https://arxiv.org/abs/2611.33893) | Medido | Tareas al azar: +1 a 5 puntos por 2,6-3,8 veces el coste. A igual coste el equipo no gana, salvo tarde en ejecuciones largas. Con un modelo, pedir al agente solo que compruebe contra el programa de referencia recupera la mayor parte de la ventaja en tareas difíciles |
| [Un agente optimizado contra varios](https://arxiv.org/abs/2612.28759) | Medido | Con los modelos nuevos probados, uno solo iguala o gana, y suele costar menos. Con modelos más débiles a veces gana el equipo |
| [Subagentes en 354 tareas](https://arxiv.org/html/2610.10263v1) | Medido | De −11,9 a +2,3 puntos en conjunto; 1,41 a 3,31 veces los tokens |
| [CooperBench](https://arxiv.org/html/2601.13295v2) | Medido | Dos agentes que cooperan logran un 30 % menos de éxito que uno que hace las dos partes |
| [CAID](https://arxiv.org/html/2603.21489v2) | Medido, a favor | Hasta +25,6 puntos en PaperBench y +14,7 en Commit0, con más coste |
| [Revisión cruzada](https://arxiv.org/html/2607.21656v1) | Medido | Depende de quién revisa a quién: 71,6 → 89,7 % en un sentido y 91,4 → 82,8 % en el otro |

## Qué se concluye

1. Un equipo no gana por norma y suele costar más. Hay resultados en los dos sentidos: decide la tarea y el modelo.
2. Repartir solo lo independiente. Los agentes que se coordinan sobre lo mismo rinden peor.
3. Comprobar contra algo real puede aportar tanto como añadir agentes.
4. No se encontró ningún estudio de un flujo como el de Cloz (tickets, revisión y arreglo).

## Qué hace cloz

- Reparte por tickets con dependencias, un contexto por worker (`scripts/lib/spawn.mts`).
- Evita el equipo en tareas pequeñas (`scripts/small.sh`, `skills/cloz-orchestrate/SKILL.md`).
- El perfil elige quién revisa: `REVIEW=` en `profiles/*.conf`, leído por `reviewer()` en `scripts/lib/finish.mts`.
- Investiga en la web con `profiles/research.conf` y contrasta las fuentes con `skills/cloz-source-review/`.
- **Sin medir:** si el flujo completo supera a un agente solo. `bench/run.sh` mide un worker y `bench/review.sh`, la revisión.

## Prueba: Cloz contra un agente solo, fuera del código

**Regla, escrita antes de lanzar.** Cloz gana un encargo si el humano prefiere su informe **y** tiene menos afirmaciones falsas. Si no gana con claridad en 3 encargos, el trabajo que no es código se hace con **un agente y un revisor**, sin spec ni tickets.

### Encargo 1 de 3 (2026-12-29): comparar Cloz con otros sistemas. No lo gana Cloz

Mismo modelo y mismas herramientas. Cloz: 2 investigadores, un revisor por parte, 1 redactor y revisión final.

| | Agente solo | Cloz |
|---|---|---|
| Afirmaciones clave sostenidas por su fuente | 14 de 15 | 12 de 16 |
| Contradichas o deformadas | 1 | 4 (3 y 1) |
| Tiempo hasta el informe | 149 s | unos 305 s de trabajo (el camino más largo, sin esperas ni revisión final) |
| Coste | no quedó registrado | 2,47 $ (1,99 $ sin la revisión final) |
| Preferencia del humano, a ciegas | indiferente | indiferente |

- **La revisión sí aportó.** En las dos partes de Cloz encontró 4 afirmaciones contradichas y una omisión grave (un producto que anunció su cierre y luego lo revirtió). El agente solo, sin revisión, cayó justo en ese error.
- **El redactor estropeó parte.** Corrigió lo señalado y añadió 3 afirmaciones falsas, todas sobre este repo. Encaja con los arreglos de código: 6 de 10 fallos eran casos nuevos del mismo problema ([datos](harness-bucles-verificacion.md#fallos-de-revisión-con-formato)).
- **Coinciden en lo importante:** los dos piden ejecutar pruebas antes de fusionar, un tope de gasto por feature e ignorar los enjambres.

**Cautelas:** una sola pasada; el humano había visto fallos de los informes antes de elegir; los revisores no comprobaron las mismas afirmaciones en cada lado; falta un coste. No decide nada por sí solo.

**Para los encargos 2 y 3:** probar el registro de coste antes de lanzar, no enseñar las revisiones hasta que el humano elija y añadir un tercer lado, **un agente más un revisor que devuelve los fallos una vez**, que es la alternativa real. Informes con sus errores marcados: [agente solo](notas/encargo-1-agente-solo.md) y [Cloz](notas/encargo-1-cloz.md).

## Contraste de un análisis externo (2026-12-29)

Un asistente que leyó la documentación, no el código, propuso convertir Cloz en un sistema para cualquier trabajo. Comprobado contra el repo:

| Decía que falta | Realidad |
|---|---|
| Investigación web | Se hacía con `curl`; faltaban buscador y revisión de fuentes. Hecho: `profiles/research.conf` |
| Banco propio | Existe: `bench/run.sh`, `bench/compare.py` |
| Coste por tarea aceptada | Existe: `cloz-usage-log score` |
| Niveles según complejidad | Existen: `cloz-small`, features de un ticket, `explore` sin ticket |
| Registro estructurado | En buena parte: `events.jsonl` y `usage.jsonl` |
| Aislamiento por worker | **Cierto.** Solo hay límite de memoria y una imagen Docker opcional |
| Memoria útil | **Cierto.** El índice de este repo está vacío |
| Comparar el equipo con un agente solo | **Cierto.** Empezado aquí, fuera del código |

## Mejoras pequeñas

- **Tope de gasto por feature.** El coste se registra (`scripts/lib/usage.mts`), pero el freno mira la cuota del plan (`scripts/lib/budget.mts`). Propuesta en [ROADMAP](../../ROADMAP.md).
- **Ejecutar las pruebas del proyecto al fusionar.** Los dos informes la ponen primera. **Ojo:** la comprobación escrita para cada ticket ya se midió y se descartó, 0 cazados de 20 ([datos](harness-bucles-verificacion.md#comprobación-en-sombra)). Ejecutar la batería entera sobre el resultado fusionado es otra cosa y está sin medir: habría que probarla en sombra antes de construirla.

## Apuestas locas

### 1. Sin equipo fuera del código
- **Idea:** borrar spec, tickets y reparto para todo lo que no sea programar. Un agente y un revisor.
- **Prueba:** los encargos 2 y 3, con los tres lados.
- **Medida:** afirmaciones falsas, coste, tiempo y preferencia.
- **La mata:** que Cloz gane con claridad los dos que quedan.

### 2. Sin equipo tampoco en el código
- **Idea:** una feature entera con un agente y un revisor, sin repartir en tickets.
- **Prueba:** repetir features ya fusionadas desde su commit anterior, con el mismo presupuesto. `bench/run.sh` hoy solo repite tickets sueltos.
- **Medida:** tests de la feature real, coste y tiempo.
- **La mata:** que pase menos tests que el flujo por tickets.

## Descartado

- **Paquetes por dominio** (investigación, negocio, datos…), con su propio formato: un perfil más una skill ya hacen eso.
- **Quitar Git para el trabajo que no es código:** basta `git init` en una carpeta. Comprobado con workers `research` lanzados desde una así.
- **Enjambres de decenas de agentes:** no se encontró ninguna comparación con un agente solo.

## Sin comprobar

- Tickets con worktree y fusión cuyo resultado sea un documento: en la prueba se usaron encargos libres.
- Datos, correo o calendario. Las acciones externas piden antes aislamiento y aprobación.
- Que el revisor de fuentes sea estable: el de código no lo es siempre ([datos](evaluacion-agentes.md#resultados)).
