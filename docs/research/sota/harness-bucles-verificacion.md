# Harness, bucles y verificación

Revisado: 2026-12-24, contra `develop` (`88910f8`). Citas de `finish` actualizadas después a `finish.mts` (`6060d61`).

## Fuentes

| Fuente | Tipo |
|---|---|
| bubbdex, [*Harness, Memory, Loops & Graphs*](https://x.com/bubbubbdex/status/2129596721445454323), 2026-12-06 | Opinión: no trae datos ni código. Leído el texto; no las tablas, que son imágenes |

| [*Harness, Loops and Graphs*](https://x.com/thedelost/status/2130631025994629299), 2026-12-09, publicado por @thedelost (pide seguir a @hanakoxbt) | Opinión: pseudocódigo sin mediciones, y vende un curso. Leído el texto; no las imágenes. Muy parecido al anterior: no cuenta como confirmación independiente |

Lo que añade el segundo: si un paso no distingue lo válido de lo inválido, encadenar más pasos «escala la incertidumbre». Primero el validador, después más agentes.

Falta contrastarlos con fuentes que midan.

## Qué dice, y qué hace cloz

| Idea del artículo | cloz hoy |
|---|---|
| Contrato con criterios comprobables | **Parcial.** El ticket exige casillas de aceptación, pero se comprueba la forma, no el contenido (`scripts/ticket-check.sh:4`) |
| La verificación no depende de quien ejecuta | **Parcial.** Otro agente revisa el diff, pero la evidencia de un DONE es texto que escribe el propio worker (`scripts/lib/finish.mts:413`) |
| La aprobación vale solo para la versión revisada | **Sí.** Se fusiona solo si el commit es el revisado (`scripts/lib/finish.mts:278-288`) |
| Dependencias entre tareas | **Sí.** `cloz-spawn` rechaza un ticket con una dependencia sin terminar (`blockersDone` en `scripts/lib/spawn.mts`) |
| Bucles con salida clara: éxito, presupuesto, atasco | **Parcial.** Hay un solo arreglo automático por ticket (`scripts/lib/finish.mts:344-376`) y aviso de presupuesto (`scripts/budget-watch.sh`). No encontré detección de atasco |
| Devolver solo lo que falló | **Sí.** El arreglo sale del informe de la revisión |
| Recuperar comprobando la realidad, no repitiendo | **Parcial.** Se detectan workers muertos, y la decisión ofrece relanzar (`scripts/lib/finish.mts:312-327`). Si antes se comprueba lo ya hecho: sin comprobar |
| Separar contexto, memoria, estado e historial | **Estructura sí, memoria no.** Hay estado y eventos (`scripts/emit.sh`), pero el índice de memoria está vacío |
| Mejorar con fallos reales y medir el cambio | **Casi nada.** Hay eventos y un backtest de riesgo (`scripts/risk.py:75`), pero nada compara el flujo antes y después de un cambio |

## Mejoras pequeñas

1. **Que cloz ejecute la comprobación del ticket.** **Descartado** tras medirlo, en «Comprobación en sombra».
2. **Motivo de parada en el informe.** Separar «atascado», «sin presupuesto» y «falta una decisión», que hoy caben todos en `BLOCKED`.

## Comprobación en sombra

**Medida sin tocar el motor: no caza lo que se le escapa al revisor (resultado abajo).** El humano eligió: le cuesta más un rechazo injusto que un «hecho» falso, y la comprobación la escribe el planificador.

**De dónde sale.** `feat/worker-health` ya exige una línea `Verify:` en el ticket y ejecuta el comando al recibir un DONE. Está escrito sobre el `finish.sh` antiguo: hay que portarlo a `finish.mts`. Al primer fallo marca BLOCKED y avisa al humano; aquí se propone lo contrario.

**Diseño**
1. El planificador escribe comportamiento, no nombres de funciones ni textos literales.
2. Cloz ejecuta el comando antes de lanzar al worker. Si ya sale verde, no demuestra el trabajo; si no arranca, está roto. Un refactor declara que verde antes y después es lo correcto.
3. Un fallo vuelve primero al worker, con la salida exacta y un intento.
4. El worker puede impugnar la comprobación con pruebas, pero no editarla. Decide el revisor.
5. Solo veta un fallo que se repite. Uno intermitente o por tiempo agotado es un aviso para el revisor.
6. En verde no aprueba nada: el revisor busca qué criterio quedó sin probar.

**Prueba:** 20 tickets en sombra: se ejecuta y se apunta, no bloquea.

**Sigue si** caza al menos 2 «hecho» falsos que el revisor dejó pasar.

**La mata:** más de 1 de cada 20 vetos habría sido injusto, o la mayoría de tickets acaba en `Verify: none`. Umbrales propuestos, sin base estadística: 20 tickets dan una señal, no una prueba.

**Límite conocido:** no caza un criterio que el comando no mira, como el sitio que faltaba en `f446a68` ([evaluación](evaluacion-agentes.md)).

**Resultado (medido, 2026-12-25).** Opus escribió la comprobación viendo solo el ticket, su spec y el código anterior. Se ejecutó contra trabajos ya terminados, en la caja aislada de `bench/run.sh`.

| Prueba | Resultado |
|---|---|
| 14 tickets, código anterior y trabajo entregado | Las 14 fallan antes y pasan después |
| 16 trabajos del banco que pasan los tests ocultos y el revisor aprobó | 0 rechazados |
| 20 que fallan los tests ocultos y el revisor aprobó | **0 cazados** |
| 14 que fallan los tests ocultos y el revisor rechazó | 1 cazado |
| 2 rechazados por el revisor en tickets reales | 0 cazados |

- **Coste:** 7,20 $ las 14, unos 0,51 $ cada una. La mediana de un ticket fusionado, con revisión y arreglos, es 0,56 $.
- **Por qué no caza:** worker y planificador leen el mismo ticket; lo que uno pasa por alto suele faltar también en la comprobación. En `f446a68` el planificador dejó escrito que no cubría `crew-inbox.ts`, justo donde fallaban dos trabajos.
- **Cautelas:** los 20 son solo 6 tickets, y varios tests ocultos piden más que el ticket ([evaluación](evaluacion-agentes.md)): no son 20 «hecho» falsos. Todos son tickets de cloz. En `graph-engine/08` la comprobación se ejecutó a medias, sin LangGraph.
- **No medido:** si sirve contra un worker que no hace el trabajo, porque ninguno de estos lo dejó sin hacer.
- Datos y scripts, fuera del repo: `~/.local/state/cloz/bench/verify-sombra/`.

## Fallos de revisión con formato

**Medida sobre arreglos pasados y descartada (2026-12-25).** La propuesta era que el revisor escribiera una línea por fallo, que Cloz pudiera leer:

```
F1 | must  | finish.mts:440 | un worker puede saltarse su revisión | REPRO: none
F2 | minor | finish.mts:338 | el id corto se ignora                | REPRO: none
```

- **Para qué:** el humano eligió que, si el primer arreglo automático falla, haya otro solo si el defecto se comprueba con un comando y no es el mismo de antes. Si no, se le pregunta. Hoy no se puede decidir: los fallos son texto libre, y nunca se lanza el arreglo de un arreglo (`scripts/lib/finish.mts:348`).
- **`REPRO: none` es válido:** significa que Cloz no puede comprobarlo solo, no que el fallo valga menos.
- **No se pide número de criterio.** En `auto-review-scope/02`, el fallo principal (un worker podía editar su ticket y evitar la revisión) no incumplía claramente ninguna casilla y se encontró leyendo código. Exigirlo empujaría a callarlo o a inventar un criterio.
- **Orden:** iba después de la comprobación en sombra, ya descartada; sin ella, decidir de nuevo si merece la pena. Más intentos con un juez que falla dan más ocasiones de aprobar algo malo.
- **Sin resolver:** cómo saber que un fallo es «el mismo» si el revisor lo describe de otra forma. Idea: que la segunda revisión marque cada etiqueta anterior como `fixed` o `still open`.
- **Avisos del worker:** en ese mismo ticket avisó del riesgo en `NOTES` y aun así dijo DONE. Ahora una línea `RISK:` anula el `**Review:** no` y llega destacada al revisor (`risks` en `scripts/lib/finish.mts`). Depende de que el worker la escriba.

**Resultado (medido, 2026-12-25).** Leídos los informes de los 24 tickets de arreglo de cloz-crew (21 automáticos). Regla escrita antes de leerlos: se descarta la lista única de fallos por ticket, compartida por revisor y worker, si más de la mitad de los fallos de las segundas revisiones rechazadas son nuevos.

| Segunda revisión | Resultado |
|---|---|
| Aprobada a la primera | 17 de 24 |
| Rechazada al menos una vez | 7 de 24: 8 rechazos, 10 fallos principales |
| El mismo fallo, a medio arreglar | 2 de 10 (`07-fix-decide-typescript`, `12-fix-one-report-end-to-end`) |
| Un caso nuevo del mismo problema | 6 de 10 (`11-fix-policy-swapped-value-blocks`, `14-fix-policy-only-real-commands`, `19-fix-short-destructive-confirm` tres, `24-fix-merge-after-review`) |
| Distinto | 2 de 10 (`14-fix-policy-only-real-commands` segunda ronda, `16-fix-resume-alone`) |

- **Por qué no sirve:** una etiqueta solo sigue el fallo ya señalado. En 8 de 10 saldría `fixed` y el nuevo aparecería igual.
- **Lo que falla es el arreglo:** tapa el caso y deja otro parecido. Pedir la causa en el ticket no está demostrado: 14 y 19 ya decían «do not chase cases» y su primera ronda también falló.
- **Cautelas:** pocos casos, clasificados por un solo agente al leer, sin reproducir los fallos. Si los 6 casos nuevos del mismo problema contaran como repetidos, la regla no descartaría la lista única.

## Propiedades en sombra

**Medida y descartada (2026-12-29): no cazó ninguno de los segundos fallos.** La propuesta era exigir, tras un FAIL, un test por propiedades de toda la clase del fallo. Por cada arreglo rechazado, un `claude-sonnet-5-6` vio el código anterior y solo el primer informe, escribió la propiedad en la caja de `bench/run.sh` y se ejecutó contra ese arreglo. Regla previa: sigue si caza 3 de 6.

| Arreglo | Segundo fallo | Variantes que generó la propiedad | Resultado en el arreglo |
|---|---|---|---|
| 11 | una asignación numérica cambia el objetivo | otros prefijos (`cd`, `D=`, `export`) | pasa |
| 14 | `cat` dentro de grupos, funciones o `eval` | otros casos | falla, por otros motivos |
| 19 (3 fallos) | git en otro idioma, parte destructiva recortada, `assume-unchanged` | otros casos | falla, por otros motivos |
| 24 | el proceso muere entre dos escrituras | órdenes de eventos, sin muertes | pasa |

- **Las 4 propiedades fallaban sobre el código anterior** (45 a 421 variantes en las tres con recuento): cubren lo que dice el informe, no lo que no dice.
- **Coste:** 1,25 $ las 4.
- **Cautelas:** una pasada, un modelo, 4 arreglos, todos de cloz. No se comprobó si los otros fallos de 14 y 19 son defectos reales.
- **No medido:** que la propiedad la escriba quien revisa, con el arreglo delante.
- Datos y script, fuera del repo: `~/.local/state/cloz/bench/prop-sombra/`.

## Apuestas locas

### 1. Banco de pruebas propio
- **Idea:** guardar tickets ya resueltos, con su commit de partida y sus tests, y repetirlos con cada cambio de prompt, modelo o flujo. Ningún cambio del flujo entra por intuición.
- **Prueba:** 10 tickets reales, dos configuraciones.
- **Medida:** tickets aceptados, coste y arreglos necesarios.
- **La mata:** que repetir la misma configuración varíe tanto como cambiarla.

### 2. Sin informe del worker
- **Idea:** borrar el `STATUS` que escribe el worker. El resultado sale solo de ejecutar la comprobación sobre su commit.
- **Prueba:** calcularlo en paralelo en 20 tickets, sin que decida nada.
- **Medida:** en cuántos discrepa del informe, y quién tenía razón.
- **La mata:** que la mayoría de tickets no admita una comprobación ejecutable.

### 3. Dos intentos en vez de revisar y arreglar
- **Idea:** en tickets difíciles, lanzar dos workers independientes y quedarse con el que pase las comprobaciones, en vez de la cadena revisión, arreglo y nueva revisión.
- **Prueba:** 5 tickets que ya acabaron en FAIL.
- **Medida:** coste total y tiempo hasta fusionar, frente a la cadena original.
- **La mata:** que ambos fallen en lo mismo.

## Descartado

- **Comprobación del ticket ejecutada por cloz** (2026-12-25, decisión del humano): 0 cazados de 20 que se le escaparon al revisor, y casi dobla el coste del ticket. Datos en «Comprobación en sombra». Se reabre si aparecen workers que dicen DONE sin haber hecho el trabajo.

- **Test por propiedades tras un FAIL** (2026-12-29, decisión del humano): 0 de 6 segundos fallos cazados. Datos en «Propiedades en sombra».
- **Etiquetas de fallo y lista única de fallos** (2026-12-25): solo 2 de 10 fallos eran el mismo de antes. Datos en «Fallos de revisión con formato».
- **Cortar llamadas repetidas** (2026-12-25): en 415 sesiones de workers, ninguna repitió una llamada con el mismo resultado; 5 repitieron una llamada con resultado distinto. No descarta atascos de otro tipo, como un comando parado.
- **Sacar las pruebas de la sesión en vez del informe** (2026-12-25): de 349 menciones de tests en `CHECKS` de informes DONE, 12 sin ejecución localizada y 6 con error en la última. Varias decían «not rerun» o contaban el fallo; ninguna mentira demostrada, pero no se revisaron todas a fondo.
- **Informe del worker con esquema estricto** (2026-12-25): 7 de 980 informes con formato inválido; 6 parecen pruebas y 1 es real (`STATUS: PARTIAL`).

## Sin comprobar

- Cuántos tickets admiten una comprobación: 94 de 184 mencionan un test ejecutable (búsqueda de texto en `.scratch/`, orientativo).
- Si al cambiar un ticket ya hecho se revisan los que dependían de él.
- Que el fallo del worktree en `cloz/worker-health/01` ocurra al ejecutarlo; solo se vio leyendo el código.
- Cuántos `BLOCKED` son atascos. El registro tiene 102 `worker.blocked`, sin separar por ese motivo.
