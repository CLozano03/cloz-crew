# Harness, bucles y verificación

Revisado: 2026-12-24, contra `develop` (`88910f8`).

## Fuentes

| Fuente | Tipo |
|---|---|
| bubbdex, [*Harness, Memory, Loops & Graphs*](https://x.com/bubbubbdex/status/2129596721445454323), 2026-12-06 | Opinión: no trae datos ni código. Leído el texto; no las tablas, que son imágenes |

Falta contrastarlo con fuentes que midan.

## Qué dice, y qué hace cloz

| Idea del artículo | cloz hoy |
|---|---|
| Contrato con criterios comprobables | **Parcial.** El ticket exige casillas de aceptación, pero se comprueba la forma, no el contenido (`scripts/ticket-check.sh:4`) |
| La verificación no depende de quien ejecuta | **Parcial.** Otro agente revisa el diff, pero la evidencia de un DONE es texto que escribe el propio worker (`scripts/finish.sh:181-184`) |
| La aprobación vale solo para la versión revisada | **Sí.** Se fusiona solo si el commit es el revisado (`scripts/finish.sh:93`) |
| Bucles con salida clara: éxito, presupuesto, atasco | **Parcial.** Hay un solo arreglo automático por ticket (`scripts/finish.sh:133-140`) y aviso de presupuesto (`scripts/budget-watch.sh`). No encontré detección de atasco |
| Devolver solo lo que falló | **Sí.** El arreglo sale del informe de la revisión |
| Recuperar comprobando la realidad, no repitiendo | **Parcial.** Se detectan workers muertos, y la decisión ofrece relanzar (`scripts/finish.sh:132`). Si antes se comprueba lo ya hecho: sin comprobar |
| Separar contexto, memoria, estado e historial | **Estructura sí, memoria no.** Hay estado y eventos (`scripts/emit.sh`), pero `memory/INDEX.md` está vacío |
| Mejorar con fallos reales y medir el cambio | **Casi nada.** Hay eventos y un backtest de riesgo (`scripts/risk.py:75`), pero nada compara el flujo antes y después de un cambio |

## Mejoras pequeñas

1. **Que cloz ejecute la comprobación del ticket.** Ya está escrito y sin fusionar en `cloz/worker-health/01` (`ac0c909` y siguientes). Hay que adaptarlo: según una lectura previa, ejecuta en el checkout principal y no en el worktree del worker.
2. **Motivo de parada en el informe.** Separar «atascado», «sin presupuesto» y «falta una decisión», que hoy caben todos en `BLOCKED`.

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

Nada todavía.

## Sin comprobar

- Que el fallo del worktree en `cloz/worker-health/01` ocurra al ejecutarlo; solo se vio leyendo el código.
- Cuántos `BLOCKED` son atascos. El registro tiene 102 `worker.blocked`, sin separar por ese motivo.
