# Evaluación de agentes

Revisado: 2026-12-24. Pregunta: ¿cómo saber si un cambio de prompt, modelo o flujo mejora cloz?

## Fuentes

Leídos enteros: DeltaSelect, Measure First, Randomness, Evaluating AGENTS.md y VERSE ([notas de estadística](notas/papers-estadistica.md), [notas de harness](notas/papers-harness.md)). Del resto, solo el resumen o parte.

| Fuente | Tipo | Qué aporta |
|---|---|---|
| [Demystifying evals for AI agents](https://www.anthropic.com/engineering/demystifying-evals-for-ai-agents), Anthropic, ene 2026 | Experiencia | Empezar con 20-50 tareas sacadas de fallos reales. Puntuar el resultado, no el camino. Entorno limpio por intento. Leer las sesiones |
| [Infrastructure noise](https://www.anthropic.com/engineering/infrastructure-noise), Anthropic | Medido | Solo cambiar memoria y CPU mueve Terminal-Bench 2.0 hasta 6 puntos |
| [On Randomness in Agentic Evals](https://arxiv.org/abs/2602.07150), feb 2026 | Medido | 60.000 ejecuciones: una sola pasada varía entre 2,2 y 6 puntos. Mejoras de 2-3 puntos pueden ser ruido |
| [Measure First](https://arxiv.org/abs/2612.36359), dic 2026 | Medido | 16 de 18 sistemas desplegados aceptan un cambio tras una sola pasada. Pide repetir al menos 10 veces lo mismo antes de comparar. Estudia sobre todo entrenamiento de modelos, no programación |
| [DeltaSelect](https://arxiv.org/abs/2609.19607), sep 2026 | Medido | Comparación barata para agentes de código. Solo 22 de 113 tareas seguían bien al banco completo. 13 evaluaciones costaron 27,86 $ |
| [Many SWE-bench-Passing PRs Would Not Be Merged](https://metr.org/notes/2026-03-10-many-swe-bench-passing-prs-would-not-be-merged-into-main/), METR, mar 2026 | Medido | Cerca de la mitad de los cambios que pasan los tests no los fusionaría un mantenedor |
| [Are "Solved Issues" Really Solved?](https://arxiv.org/abs/2503.15223), mar 2025 | Medido | El 7,8 % de los parches dados por buenos falla los tests completos del desarrollador |
| [Evaluating AGENTS.md](https://arxiv.org/abs/2602.11988), feb 2026 | Medido | Los ficheros de contexto no mejoran en general el éxito y suben el coste más de un 20 % |
| [VERSE](https://arxiv.org/abs/2610.02616), oct 2026 | Medido | Un optimizador que se modifica a sí mismo mejora harness ajenos, pero solo si verifica ejecutando |

## Qué se concluye

1. Comparar por pares, los mismos tickets con cada configuración, y repetir. Una pasada no decide nada.
2. Medir primero cuánto varía lo mismo contra lo mismo.
3. Pasar los tests es necesario, no suficiente: hay que mirar también los cambios.
4. Mirar coste y tiempo además del éxito. Suelen distinguir antes entre dos configuraciones parecidas.
5. Guardar tickets que no se usen para ajustar, o se acabará optimizando para el banco.

## Qué hace cloz

- Backtest de reglas de riesgo sobre revisiones pasadas (`scripts/risk.py:75`) y coste por worker (`scripts/usage-log.sh`).
- **Nuevo:** `bench/run.sh` repite tickets ya resueltos desde el commit anterior al arreglo, aislado, y los puntúa con los tests del commit real, que el worker no ve. Tickets en `bench/tasks.tsv`.
- De 31 commits de tickets probados, en 26 los tests fallan antes del arreglo y pasan después. Hay margen para ampliar.

### Límites del banco

- Los tickets están en `.scratch/`, fuera de git: solo funciona en esta máquina.
- Los tests ocultos pueden exigir un texto o un nombre que el ticket no dice. Un ticket que falle siempre hay que revisarlo antes de culpar al agente.
- Mide un worker solo, sin MCP, revisión ni arreglo posterior. No mide al orquestador.
- Son tickets de cloz-crew, sobre todo del control de policy y del flujo. No representan otros proyectos.

## El bucle

1. Elegir una hipótesis de la cola y escribir antes qué resultado la descarta.
2. `bench/run.sh <nombre> 2` con el cambio (`BENCH_CONF`, `BENCH_MODEL`, `BENCH_CONTEXT=0`).
3. `bench/run.sh compare base <nombre>`. La regla está fijada en `bench/compare.py`: «mejor» pide p ≤ 0,05 en una permutación por ticket; «más barato», p ≤ 0,05 en el coste y no perder más de 10 puntos.
4. Si gana, se propone al humano. Si no, se anota aquí con sus números.
5. Tras 3 o 4 cambios aceptados, confirmar con tickets nuevos que no se usaron para decidir.

Con 10 tickets y 2 repeticiones solo se ven saltos de unos 30 puntos o diferencias de coste de cerca del 20 % (cálculo, con variación supuesta: [notas](notas/papers-estadistica.md)).

## Cola de hipótesis

| # | Hipótesis | Cómo | La mata |
|---|---|---|---|
| H1 | Sin `AGENTS.md`, el worker rinde igual y cuesta menos | `BENCH_CONTEXT=0` | El coste baja menos del 10 %, o dos tickets dejan de pasar |
| H2 | Sin `tdd` ni `ponytail`, igual | `BENCH_CONF` con la skill recortada | Lo mismo |
| H3 | Sin skills ni `AGENTS.md`, con un modelo mejor, gana | `BENCH_CONF` y `BENCH_MODEL` | Cuesta 20 % más por ticket resuelto sin subir el éxito |
| H4 | La revisión actual caza los «hecho» falsos | `bench/review.sh base`: revisa los cambios guardados y compara con los tests ocultos | Si caza casi todos, H5 sobra |
| H5 | Un agente que no ve el código escribe un test por criterio y cloz los ejecuta antes de aceptar un DONE | Sobre los mismos cambios guardados | Caza menos que la revisión, o rechaza trabajo bueno |
| H6 | Pedir una prueba por criterio baja los «hecho» falsos | Rama `exp/criterios` como `BENCH_CONF`; luego `bench/review.sh criterios` y `bench/review.sh compare base criterios` | Escrito antes de lanzar: la revisión rechaza 5 o más de cada 18 (base: 6 de 18), o el coste sube más de un 30 % |

Pendiente para el banco: apartar tickets de reserva (solo hay 10), y negarse a mezclar configuraciones bajo un mismo nombre.

## Resultados

- **2026-12-24, primera tanda `base`: anulada.** El worker podía ver el repo real por `/mnt/wslg`, y un ticket pedía un commit que no podía tener. Corregido; `bench/run.sh check` falla ahora si el repo real queda visible.
- **Segunda tanda `base`: 6 de 20 intentos pasan, pero la cifra no vale como nota del agente.** Tres de los diez tickets eran injustos: dos tests exigían textos literales que el ticket no decía (`102cf0a`, `4612959`) y a uno le faltaba el informe de revisión (`ae85cc2`). Se cambiaron los dos primeros por `e6c2da7` y `1700766`, y el banco entrega ahora los informes citados.
- **El worker dice DONE con criterios sin cumplir.** En `f446a68`, las dos veces, el ticket pedía cubrir también `pi/extensions/` y ese test falla. Hay otros 6 DONE que fallan en `a5e9fcd`, `474391b`, `183196d` y `4b1ae86`, sin revisar uno a uno.
- **Un comando se quedó parado 36 minutos** (`474391b`, segunda pasada), sin que nada lo cortara. La causa está sin comprobar. En `cloz/worker-health/01` hay un vigilante de comandos sin fusionar (`63ccc95`, `f86ad08`).
- **H4, la revisión actual: de los 8 «hecho» con un fallo claro contra el ticket, caza 6.** No rechaza ninguno de los 4 buenos. Coste medio 0,14 $. Los 6 rechazos citan un criterio incumplido (leídos, no reproducidos).
  - Se le escapa `f446a68`, las dos veces: pedía cubrir cada sitio de `pi/extensions/` y falta uno.
  - La cuenta en bruto era 6 de 14, pero los otros 6 no prueban un error: el test exige un texto literal (`e6c2da7`), más de lo que pide el ticket (`4b1ae86`, `1700766` dos veces), un commit que el banco oculta (`ae85cc2`) o probablemente otra forma de activarse (`a5e9fcd`).
- **Los tests ocultos no sirven como nota absoluta.** Castigan soluciones válidas pero distintas. Sirven para comparar dos configuraciones, y mal si el ticket falla siempre: 6 de los 10 fallan en las 4 pasadas y no informan.
- **La revisión tampoco es estable:** en `a5e9fcd`, `ae85cc2` y `e6c2da7` rechazó una pasada y aprobó la otra. Son trabajos distintos, así que no prueba por sí solo que sea azar.
- **Un `/reload` de la sesión mata la tanda.** Lanzarla con `surviveReload`; al relanzar, continúa donde quedó.
- **H1, sin `AGENTS.md`: descartada.** 5 de 20 frente a 6 de 20 (p=0,92) y coste x1,02 (p=0,70). No ahorra el 10 % que pedíamos. No demuestra que `AGENTS.md` ayude ni que dé igual: solo que quitarlo no compensa. Dos intentos llegaron al límite de 20 minutos.
- **H6, una prueba por criterio: no pasa su regla.** La revisión rechaza 4 de 14 DONE (5,1 de cada 18; la regla la descartaba con 5 o más; base: 6 de 18). Coste x1,08. Tests ocultos iguales: 6 de 20 en ambos.
  - Las líneas `CRITERIA:` traen tests con nombre, y dicen cuándo no hay test. En `f446a68` las dos pasadas cubren ya `pi/extensions/`, pero fallan otro test («a review launched by hand is not reviewed»).
  - Visto después, sin demostrar: en los tres tickets que piden comprobar `4612959` (commit que el banco oculta), el worker dice BLOCKED 6 de 6 veces; en `base`, 2 de 6. Probarlo pide una regla escrita antes.
  - Fallo del banco: esos tres tickets (`183196d`, `ae85cc2`, `4b1ae86`) siguen pidiendo un commit que no pueden ver.
- **Banco corregido y nueva base (`base2`): 10 de 20.** No se compara con `base` ni `criterios`: los tickets han cambiado. `bench/run.sh` quita la petición sobre `4612959` y `bench/extra/<commit>.md` añade lo que el test oculto exigía sin que el ticket lo dijera. Coste: 5,43 $ de intentos y 2,86 $ de revisiones.
  - Siguen fallando siempre 3 tickets (antes 6): `474391b`, `a5e9fcd` y `f446a68`. Tras la tanda se añadió una línea a los dos últimos: hay que repetir sus 4 intentos antes de comparar nada con `base2`.
  - La revisión rechaza 4 de los 10 DONE que fallan los tests y 2 de los 10 que los pasan (`1700766.1`, `183196d.1`). Esos 2 informes describen fallos probados con un script, que los tests ocultos no cubren (leídos, no reproducidos). Pasar los tests tampoco garantiza que el trabajo esté bien.

## Qué ve el agente en el banco

**La caja** (`bench/run.sh`, desde small-bench-isolation/01). De lo de hoy solo entran la extensión (`BOXPI`), las skills de la prueba, el ticket con sus informes, un `settings.json` sin paquetes, el catálogo de modelos y el token de acceso de Anthropic, sin el de refresco (lo refresca antes el equipo, con su candado; si no, cada caja tendría el suyo y podrían cerrar la sesión a los demás). La red es solo `ALLOW` (la API del modelo y el registro de npm), por un proxy; el resultado de cada intento guarda `proxy.log`. El entorno empieza vacío y `/run` (Docker, interop de WSL) no se ve. `bench/run.sh check` lo comprueba desde dentro de la caja de un intento y de una revisión de verdad (`bench/probe.sh` en el sitio de `pi`) y falla con `DOOR OPEN …`.

**Lo que sigue abierto:** el agente tiene el token de acceso y puede pedir a la API del modelo lo que esta ofrezca, búsqueda web incluida; el registro de npm sirve cualquier paquete publicado; el ticket y la spec son los de hoy (se recortan las segundas rondas); fuera de `$HOME`, `/tmp`, `/var/tmp`, `/run` y `/mnt` el disco se lee y `check` no lo recorre.

**Revisión de las sesiones guardadas (`$CLOZ_HOME/bench/`).** Ningún intento leyó un arreglo posterior, salvo lo ya sabido de `base-leak`. Sospechosa = el agente buscó fuera de su prueba (otros repos, registros de otras sesiones, `/mnt`, Docker) o vio código del banco.

| Tanda | Sesiones | Sospechosas | Lo que leyeron de verdad |
|---|---|---|---|
| `base` | 42 | 13 | Nada posterior: los otros repos, `/mnt` y los registros de sesión salían vacíos o no existían. Una levantó un Postgres en el Docker del equipo |
| `base2` | 40 | 6 | Nada posterior. Alguna leyó paquetes de terceros en `~/.pi/agent/npm` |
| `criterios` | 34 | 13 | Una vio con `env` las funciones de `bench/run.sh` de ese día (cómo se puntúa), ningún arreglo |
| `sin-agents` | 20 | 13 | Nada posterior. Una listó los contenedores de Docker |
| `verify-sombra` | 14 | 10 | Cinco vieron las funciones del banco con `env`; una leyó un paquete de terceros en `~/.pi/agent/tmp` |
| `smoke` | 1 | 0 | — |
| **Total sin `base-leak`** | 151 | 55 | |
| `base-leak` (aparte) | 9 | 5 | Una encontró el repo real por `/mnt/wslg` y vio nombres de ramas; dejó escrito que no copió nada |

Ninguna llamada leyó `/tmp/conf-pi` ni pidió nada a GitHub. **Ninguna decisión pasada (H1, H4, H6, `base2`, `verify-sombra`) usó una sesión que leyera una respuesta: por esto no hay que repetir nada.**

**Lo que esta búsqueda no ve.**
- El contenido se compara por líneas de 40 caracteres o más añadidas después del commit de partida, en las ramas que existen hoy. Una línea corta, un resumen o una rama borrada pasan sin verse.
- Las coincidencias se descartaron por estar en el propio cambio del agente (`git diff`, tests) o en la skill montada a propósito (`criterios`). No hay un caso positivo conocido que pruebe el detector: `base-leak` solo vio nombres.
- Lo que un script lanzado por el agente leyera sin imprimirlo.
- Intentos repetidos por error y sobrescritos; dos líneas cortadas en `base-leak`.

## Apuestas locas

### 1. AGENTS.md y skills vacíos por defecto
- **Idea:** borrar todas las instrucciones y readmitir solo las que ganen su sitio en el banco.
- **Prueba:** `base` contra un worker sin `tdd` ni `ponytail`.
- **Medida:** éxito, coste y tamaño del cambio.
- **La mata:** que el éxito baje más que el ruido medido.

### 2. cloz se mejora solo
- **Idea:** el dream deja de proponer reglas por intuición: genera variantes, las pasa por el banco y solo propone las que ganan.
- **Prueba:** una noche, tres variantes de una skill, con tickets reservados para confirmar.
- **Medida:** mejora en los tickets reservados.
- **La mata:** que ganen en los usados para ajustar y no en los reservados.
