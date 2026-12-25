# Harness: "Evaluating AGENTS.md" y VERSE, frente a cloz-crew

Notas de lectura del 2026-12-24. Las citas `bench/run.sh:N` son de la versión de ese día; después se añadieron `BENCH_CONTEXT=0` y `compare`.
Leídos enteros. [M] = medido · [O] = opinión o deducción mía. A = arXiv 2602.11988, V = arXiv 2610.02616.

## Respuestas cortas
- **Qué instrucciones ayudan:** ninguna categoría lo demostró. Resumen del repo, tests y herramientas no mejoran; tests y herramientas suben el coste (A §4.3, Tabla 7) [M]. "Poner solo convenciones no obvias" es su recomendación, no algo que midieran [O].
- **Escrito por humanos vs generado:** humano +2,4 puntos sobre nada (p=0,21, no significativo); humano sobre generado, significativo (p=0,038). Ambos cuestan más (A §4.2, Tabla 3) [M].
- **Cómo verifica VERSE antes de quedarse un cambio:** no bloquea nada. Las herramientas ejecutan el borrador en hasta 3 tareas (cuenta como arreglada solo si pasa 2 veces) y el optimizador decide. Luego se elige el mejor candidato en ≤12 tareas de entrenamiento y al final el mejor por validación (V §3.1, Apéndice B) [M].
- **Cuánto de la ganancia es verificar:** poco y ruidoso si el optimizador es fijo (abajo). Donde pesa es cuando el optimizador se reescribe a sí mismo.

## Paper A: Evaluating AGENTS.md
**Qué hicieron.** 4 agentes (entre ellos Sonnet 4.5 y GPT-5.2), sin fichero / generado por LLM / escrito por el equipo. SWE-bench Lite (300 tareas) y CTXbench (138 tareas, 12 repos Python).

**Números [M]**
- Generado: éxito -0,5 (SWE) y -2 (CTXbench), p=0,87 y 0,37; pasos +2,45 y +3,92; coste +20 % y +23 % (§4.2, Tabla 3).
- Humano vs nada: +2,4; pasos +3,34. El texto dice coste "como mucho 19 %", pero la Tabla 2 da 0,38→0,54 $ en GPT-5.2 (+42 %). La intro dice 7 % sobre el generado; en puntos son unos 4 (Tabla 5).
- Las instrucciones se obedecen: `uv` 1,6 usos por tarea si se nombra, <0,01 si no; herramientas propias 2,5 vs <0,05 (§4.3).
- Más razonamiento: +22 % (generado) y +20 % (humano) en GPT-5.2 (Fig. 6).
- El resumen del repo no acorta el camino hasta el fichero que hay que tocar (Fig. 4).
- Quitar la sección de tests: coste -21 % (p=0,023) y -16 % (p=0,0035), éxito sin cambio claro (Tabla 7).
- Sin ninguna otra documentación, el generado sí suma +2,7 % (Apéndice B, Fig. 12).
- Ni la longitud (Fig. 13) ni un modelo generador más fuerte (+2 en SWE, -3 en CTXbench, §4.4) lo arreglan.

**Lo que NO se deduce**
- Que no sirvan para calidad, convenciones o seguridad: solo miden tests que pasan (§5).
- Que valga fuera de Python, con una sola muestra por agente (§4.1) y tareas redactadas por LLM a partir del parche, más fáciles (70,8 % vs 57,0 %, Tabla 8).
- Que no haya ninguna instrucción útil: la potencia no da para efectos de 2 puntos.

**cloz hoy.** 10 líneas en `AGENTS.md:1-11`, varias para el orquestador (`AGENTS.md:5-7`; el worker no tiene `ask_user_question`, `profiles/implement.conf:4`). El banco usa el AGENTS.md del commit antiguo (`bench/run.sh:16-19`, 10 líneas en los 10 tickets) y no lee `CONTEXT` del perfil (`bench/run.sh:43,49-52`): hoy no puede comparar con y sin.
En `$CLOZ_HOME/bench/base/*/session.jsonl`, 9 de 9 sesiones leídas hacen `cat` del índice de memoria en su primer comando (`AGENTS.md:8`) y el índice está vacío (`memory/INDEX.md:1-3`). Ninguna leyó `docs/research/sota` [M, n=9, pasada en curso].

**Cambios**
| # | Cambio | Prueba en el banco | Medida | Lo mata |
|---|---|---|---|---|
| A1 | Añadir `BENCH_CONTEXT=0` (pasa `-nc`) a `bench/run.sh` | `base` vs `nocontext`, 10 tickets × 3 | coste y pasos por ticket, éxitos | coste baja <10 %, o 2 tickets dejan de pasar de forma repetida |
| A2 | AGENTS.md del worker sin reglas de orquestador ni de lectura (`:5-8`); van a la skill del orquestador | igual, inyectando el fichero nuevo | coste, primer comando | igual que A1 |
| A3 | Quitar "full suite" y "use `code-review`" de `skills/cloz-implement/SKILL.md:16-17` (ya lo dicen `AGENTS.md:11` y la cadena de revisión) | `BENCH_CONF` con la skill recortada | coste, segundos, éxitos | sin ahorro, o más "DONE pero falla" |

Efecto esperado pequeño: son pocas líneas [O]. A3 en el banco solo mide la parte de tests: `code-review` no se carga allí (`profiles/implement.conf:9`).

## Paper B: VERSE
**Qué hicieron.** Un LLM mejora el harness de otro agente durante 6 rondas y además el suyo propio. 110 tareas de entrenamiento, 50 de validación, 108 de test y 107 nuevas en 5 lenguajes.

**Números [M]**
- Resultado: 42,3 % vs 39,2 % del mejor rival; en tareas nuevas 37,7 % vs 29,3 % (Tabla 2).
- Reescribirse sin verificar: 31,8 %, peor que no hacer nada (34,0 %); validación elige la ronda 0. Solo verificar: 39,8 % (+0,6 sobre el fijo, dentro del error). Ambas: 41,1 % (Tabla 1).
- Ablación principal (Tabla 3, optimizador fijo): completo 37,96; sin verificación 37,65 (-0,3); sin atribución 35,80 (-2,2); sin registro entre rondas 36,73 (-1,2); base 33,95.
- Con modelos pequeños (Tabla 12): sin verificación -2,2; sin atribución -1,9; sin registro -2,5. Pruebas al azar 30,86 y con guion fijo 26,85 frente a 32,71: importa que las elija quien arregla.
- 17 de 170 ejecuciones de borrador arreglaron algo; solo 1 de cada 10 arreglos prometidos pasó después (§4.4).
- Los cambios arreglaron 148 tareas y rompieron 134; **la mitad de los cambios de resultado no se repite** (§4.4).
- Quien se reescribe aprende a probar un caso que ya pasa: 34/81 vs 2/89 (§4.4). Su regla: 2 a arreglar + 1 canario (Apéndice L).
- Leer trazas acierta el paso culpable exacto el 36,9 % de las veces (Tabla 13).
- Verificar es el 2-7 % de las ejecuciones, pero el reloj va 1,3-2,5 veces más lento (Tabla 4). Con 1-2 pruebas por candidato se pierde casi toda la ganancia; desde 4 vuelve (Fig. 8).
- Al cambiar de modelo ejecutor, el harness aprendido casi no transfiere; sí lo que arregla fallos de herramienta, como un editor que evita heredocs (Ap. G.3).

**Lo que NO se deduce**
- Una sola evolución por fila; entre repeticiones hay varios puntos (Tabla 8). Las diferencias de 1-2 puntos pueden ser ruido; el ± solo cubre repetir el test.
- "Verificar causa la ganancia": sin autoevolución, VERSE queda bajo la base en 8 de 16 comparaciones (§4.2).
- Los teoremas dan cotas con supuestos; no miden nada.
- Que a 10-26 tickets se vean mejoras como las suyas: usan 110 para ajustar y 50 para validar.

## El bucle más pequeño para 10-26 tickets [O]
1. Apartar 1 de cada 3 tickets; nunca se usan para ajustar.
2. Un cambio cada vez, con su predicción: 2 tickets que arregla (o abarata) y 1 canario que ya pasa.
3. Criba: esos 3, 2 veces cada uno (6 pruebas, ~1,5 $, ~6 min con 4 en paralelo). Si no arregla 2/2 o rompe el canario, fuera.
4. Confirmar: todos los de ajuste, 2 veces, contra `base`. Cuenta solo lo que cambia en las dos pasadas. Al final, los apartados.
5. Anotar por ticket qué se arregló y qué se rompió.

Coste calculado con 5 filas de `base/results.tsv` (media 0,23 $ y 183 s): 26 tickets × 2 = ~12 $ y ~40 min.
Aviso: con tan pocos tickets el éxito solo detecta saltos grandes (hacen falta 6 cambios discordantes, todos a favor, para p<0,05). Para recortes de instrucciones, decidir por coste pareado y usar el éxito como freno.
Ya existe: `BENCH_TASKS`, `BENCH_CONF`, repeticiones, informe (`bench/run.sh:7,63-65`). Falta: comparación pareada y apartar tickets. Hay 10 (`bench/tasks.tsv`); 26 candidatos según `docs/research/sota/evaluacion-agentes.md:33`.

**Cambios**
| # | Cambio | Prueba | Medida | Lo mata |
|---|---|---|---|---|
| B1 | `bench/run.sh compare base X`: por ticket, arreglado/roto solo si se repite; lista de apartados | `base` contra `base` | cambios falsos | si aun así salen cambios, subir a 3 pasadas; si con 3 siguen, no sirve para decidir por éxito |
| B2 | Puerta criba→confirmar como script (no como regla en prosa) | 3 cambios reales, p. ej. A1-A3 | cuántos descarta la criba que la tanda completa habría aceptado | ≥1 de 3 descartado por error |
| B3 | Antes de proponer, clasificar fallos de las sesiones con un script (atribución barata) | los fallos de `base` (hoy 102cf0a, a5e9fcd dicen DONE y fallan) | arreglos acertados con y sin el resumen, 3+3 propuestas | no acierta más |
| B4 | Repetir la comparación al cambiar `MODEL` | `BENCH_MODEL=...` con y sin skills | éxito y coste | las skills ganan igual en ambos modelos: no hace falta repetir |

## Apuesta loca
**Borrar `cloz-implement`, `tdd`, `ponytail` y el AGENTS.md del worker: queda ticket + informe. Lo que de verdad haga falta vuelve como guard o herramienta en `pi/extensions/`, no como prosa.**
- Base: A dice que la prosa se obedece y cuesta; B, que lo que sobrevive a un cambio de modelo son los arreglos de herramienta [M]. Que valga para cloz es [O].
- Amplía la apuesta de `docs/research/sota/evaluacion-agentes.md:48-52`.
- Prueba barata: rama con `SKILLS=""`, `-nc` y la línea `bench/run.sh:53` sin `/skill:cloz-implement`; 10 tickets × 2 (~5 $).
- Medida: éxitos, coste, tamaño del diff, DONE que fallan.
- La mata: 2 o más tickets pasan a fallar en ambas pasadas, o el coste no baja ≥15 %.

## Sin comprobar
- Si el worker real (no el banco) puede usar `code-review`.
- Si los 26 tickets candidatos siguen siendo reproducibles.
- La pasada `base` estaba a medias al leer (5 filas; 2 de 4 DONE fallan los tests ocultos).
