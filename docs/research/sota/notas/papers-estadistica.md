# Estadística del banco: cuántas pasadas, qué regla de aceptación

Notas de lectura del 2026-12-24. Las citas `bench/run.sh:N` son de la versión de ese día; después se añadieron `BENCH_CONTEXT=0` y `compare`.

Leídos enteros: DeltaSelect (2609.19607, «DS»), Measure First (2612.36359, «MF»), Randomness (2602.07150, «R»).
**[M]** medido · **[C]** cálculo o simulación mía (supuestos abajo) · **[O]** opinión.

## Respuesta corta
- Hoy una pasada de 10 tickets no decide nada: «aceptar si sube» acepta un cambio nulo el 38 % de las veces; con 3 pasadas, el 43 % [C].
- 10 puntos cuesta unas 19 pasadas por brazo con 10 tickets, 8 con 26. 20 puntos: 5 y 2. 30 puntos: 3 y 1.
- Regla: permutación exacta dentro de cada ticket, unilateral, α=0,05, decidida antes de lanzar.
- `bench/run.sh` no tiene regla: `report` solo imprime cada etiqueta por separado (`bench/run.sh:63-65`).

## Cuántas pasadas
Diferencia entre brazos sobre los mismos T tickets, R pasadas por ticket y brazo:
`Var(Δ) = 2v/(T·R)` → **`R ≥ (z_α + z_β)² · 2v / (T·Δ²)`**, con v = media de p(1−p) por ticket, α=0,05 unilateral, potencia 0,8, (1,645+0,842)² = 6,18.

| R por brazo (T=10 / T=26) | Δ=10 pt | 20 pt | 30 pt |
|---|---|---|---|
| v=0,10 (muchos tickets fáciles o imposibles) | 13 / 5 | 4 / 2 | 2 / 1 |
| **v=0,15** (supuesto central) | **19 / 8** | **5 / 2** | **3 / 1** |
| v=0,25 (peor caso, todos al 50 %) | 31 / 12 | 8 / 3 | 4 / 2 |

- Bilateral (z=1,96): con v=0,15, 24/10, 6/3, 3/2.
- v no está medida en cloz. De R, Tabla 1, σ 0,7–1,8 % sobre 500 tareas da v ≈ σ²·500 = 0,025–0,16 [C, supone tareas independientes].
- **Coste −20 %**, pareado en log-coste: `R ≥ 6,18 · 2s² / (T · ln(0,8)²)`, s = desviación del log-coste del mismo ticket entre pasadas.
  s=0,2: 1 / 1. s=0,35: 4 / 2. s=0,5: 7 / 3 (T=10 / 26). s no está medida. Usar R≥2 siempre para poder estimarla.
- Precio [C]: 5 filas de `~/.local/state/cloz/bench/base/results.tsv` dan 0,23 $ y 183 s por prueba. Dos brazos: T=10, R=19 = 380 pruebas, ~87 $, ~4,8 h con 4 en paralelo. T=26, R=8 = 416, ~96 $, ~5,3 h. T=10, R=5 = 100, ~23 $, ~76 min.
- Límite: esto vale para «mejora en ESTOS tickets». Para tickets nuevos se suma τ²/T (τ = cuánto cambia el efecto entre tickets, sin medir); repetir no lo reduce.

## Regla de aceptación
Simulación [C]: probabilidad de aceptar, T=10, p base 0,05–0,95 (v=0,16), 3000 repeticiones.

| R, Δ real | «sube» | «sube ≥10 pt» | permutación |
|---|---|---|---|
| 1, 0 | 0,38 | 0,38 | 0,00 |
| 3, 0 | 0,43 | 0,20 | 0,02 |
| 3, +20 | 0,97 | 0,88 | 0,53 |
| 8, 0 | 0,46 | 0,07 | 0,03 |
| 8, +10 | 0,94 | 0,54 | 0,41 |
| 8, +20 | 1,00 | 0,96 | 0,94 |

T=26: R=3, +20 → 0,91; R=8, +10 → 0,77. Con R=1 la permutación casi nunca acepta (T=10: 0,16 incluso a +30).

Propuesta para `bench/run.sh compare A B` [O]:
1. Brazos intercalados en la misma tanda, mismos tickets; `error` se repite, no se cuenta.
2. Para «mejora»: p ≤ 0,05 de la permutación por ticket (hipergeométrica exacta).
3. Para «abarata»: coste pareado menor (inversión de signos por ticket sobre log-coste, p ≤ 0,05) **y** éxito no baja más de 10 pt en la estimación. Decir que esto NO demuestra «no empeora»; demostrarlo cuesta lo mismo que detectar 10 pt.
4. Sin mirar a medias: en MF Tabla 2 [M] mirar y repetir sin corregir da 0,114 de falsos positivos.

## Elegir tickets
- [C] Con un efecto en escala logística, señal²/ruido ∝ p(1−p): informan los de p entre 0,2 y 0,8. Los de 0 % o 100 % gastan dinero (se quedan unos pocos como alarma de regresión).
- Prueba: 5 pasadas base de los 26 candidatos (130 pruebas, ~30 $, ~1,7 h). Ordenar por p̂(1−p̂)/coste, con p̂=(aciertos+1)/7. Un 0 de 5: revisar primero si el test oculto exige algo que el ticket no dice (`docs/research/sota/evaluacion-agentes.md:38`).
- Las pasadas usadas para elegir NO sirven de base: regresión a la media. Base nueva [O].
- El método de DS (percentil 5 de correlación con el banco completo) necesita decenas de configuraciones con 4 pasadas; cloz no las tiene. No copiarlo.

## No ajustar al banco
- Apartar ~10 tickets que nadie lee ni usa para idear cambios; mirarlos solo al cerrar una campaña y contar cuántas veces se han mirado. Con 10 tickets y R=5 solo ven ±20 pt.
- Mejor reserva: tickets resueltos después de congelar el candidato.
- MF Tabla 14 [M, flujos de propuestas inventados]: con 100 decisiones, «una pasada» reporta 2,17σ de ganancia de la nada; Welch k=5 acepta algo falso en el 53 % de los bucles. La ganancia se informa solo con pasadas nuevas.

## Por paper
### DeltaSelect
**Qué:** elige 8 tareas de DeepSWE y compara versiones de skills con 1 pasada.
**Números [M]:** 22 de 113 tareas con correlación p5 ≥0,50; mediana 0,321 (§1). Coste 4,18→1,75 $ (−58,1 %, 8/8 tareas, p=0,008); nota 36,46→42,36 %, p=0,326 (§5.2, Tabla 1). Misma config repetida: 20,43 y 14,84 % (§5.1); tres repetidas se movieron 0,7–4,3 pt (§5.2). Publicado frente a Codex: −21,0 y −26,1 pt, coste 1,5–3,5× (§5.1). Modelo medium sin skills: 45,50 % a 1,34 $, frente a 42,36 % a 1,75 $ con skills en low (§5.2).
**No se sigue:** que 1 pasada baste para la nota; la p usa varianza prestada de otro harness; un solo modelo, un autor, cambios mezclados; no compara su selector con uno aleatorio (§6.3); 9 tareas/113 $ es proyección (§3.8).

### Measure First
**Qué:** repite un pipeline de entrenamiento 30 veces × 16 condiciones y reproduce 11 reglas.
**Números [M]:** falsos positivos / potencia a 0,5σ: una pasada 0,458/0,672; Welch k=5 0,046/0,180 (Tabla 2). Welch por k (0,5σ; 1σ): 5→0,179; 0,423 · 10→0,295; 0,704 · 30→0,619; 0,987 (Tabla 5). σ con 5 pasadas cae fuera del IC en 6 de 16 (§3). Permutación: 0,035, peor 0,048 (Tabla 3). 16 de 18 bucles aceptan con una pasada (§4).
**No se sigue:** los σ no son los nuestros (métrica continua, no tickets de código); Welch con varianzas distintas llega a 0,073 (§5); «10 pasadas» sale de calibrar un σ externo, no es ley para permutación; los flujos de 100 decisiones son supuestos (§8).

### Randomness
**Qué:** 6 agentes × 2 temperaturas, 10 pasadas sobre SWE-bench Verified (60 000 trayectorias).
**Números [M]:** rango de una pasada 2,2–6,0 pt; σ 0,7–1,8 (Tabla 1). Detectar 2 pt: 9 pasadas; 1 pt: 36 (σ=1,5, p<0,05 bilateral, potencia 0,8; Tabla 2). pass@5 − pass@1 hasta 24,9 pt. Temperatura 0 no quita el ruido.
**No se sigue:** con 500 tareas, no con 10; sus celdas n=1 suponen σ conocida; modelos abiertos, sin compactación; con 10 pasadas, la prueba de normalidad tiene poca fuerza (Ap. B).

## Cambios para cloz (cada uno con prueba)
1. **A/A primero.** Dos etiquetas con la misma config, T=10, R=5 (~23 $, 76 min). Medir v, s y la diferencia A−A. *Muere* (la tabla de arriba) si v>0,25 o los brazos difieren con p≤0,05.
2. **`compare` con la regla de arriba.** Prueba: un test con tsv sintéticos que repita mi simulación. *Muere* si con efecto nulo acepta >5 %, o si en A/A real acepta.
3. **Registrar la configuración** en cada tanda (hash de skills y perfil, versión de pi) y negarse a añadir a una etiqueta con otra: hoy `tee -a` mezcla (`bench/run.sh:61`). Prueba: lanzar dos veces con perfiles distintos. *Muere* si nunca salta en un mes [O].
4. **Selección por p(1−p)/coste + reserva** (arriba). Medir: potencia con los 10 elegidos frente a 10 al azar sobre un cambio grande conocido (modelo menor). *Muere* si el z de los elegidos no supera al de los azarosos.

### Apuesta gorda: borrar las skills del worker y pagar un modelo mejor
- Idea: `SKILLS` vacío (hoy `cloz-implement tdd ponytail`, `profiles/implement.conf:9`) y subir modelo o esfuerzo; DS §5.2 apunta que puede ganar [M, una pasada].
- Prueba barata: `BENCH_CONF` con SKILLS vacío y `BENCH_MODEL` mayor, T=10, R=3 contra base (60 pruebas, coste según modelo). Ya solo detecta ~30 pt o cambios de coste.
- Medida: éxito, $ por ticket resuelto, tamaño del diff. *Muere* si cuesta ≥20 % más por ticket resuelto sin subir éxito con p≤0,05, o baja ≥10 pt.
- Ya propuesto en parte: `docs/research/sota/evaluacion-agentes.md:48-52`. Su «más que el ruido» necesita estos R.

## Trampas del banco actual (leídas en el código, sin ejecutar)
- `BENCH_CONF` no cambia `AGENTS.md`: cada prueba usa el del commit antiguo (`bench/run.sh:16-17,41`). La apuesta «borrar AGENTS.md» no se puede medir así.
- `cloz-implement` manda usar `code-review` (`skills/cloz-implement/SKILL.md:8`), pero solo se montan las skills del perfil más `cloz-worker-report` y va con `-ns` (`bench/run.sh:44-52`): en el banco no está.
- Solo lee `MODEL` y `SKILLS` del perfil; las herramientas van fijas (`bench/run.sh:43,52`).
- 10 tickets en `bench/tasks.tsv:2-11`; los 26 candidatos salen de `evaluacion-agentes.md:33`, sin comprobar por mí.

Supuestos de la simulación: pasadas independientes, p base {.05,.2,.35,.5,.5,.65,.8,.8,.95,.95} (repetida hasta 26), efecto como desplazamiento logístico. Script temporal: `/tmp/sim-stats.py`.
