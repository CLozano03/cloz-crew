# Una sola vía de delegación y sin billion-context

Fecha: 2026-12-23 · Estado: aceptada · Sustituye a `2026-12-18-delegacion-dos-vias.md`

## Decisión
1. **`bg_delegate` fuera** (`PI_BG_FEATURES=process` en `pi/bin/clozpi`). Se delega con `cloz-spawn`; `explore` para investigar. `bg_run` y sus compañeras se quedan.
2. **`billion-context` fuera** de `packages`.

## Por qué
- Uso aproximado en 1.272 sesiones: `bg_delegate` 17 llamadas, `compress` en 16 sesiones, `decompress` en ninguna; `bg_run`, 306 llamadas.
- `billion-context` costaba unos 7.150 tokens en la primera llamada (`docs/research/first-call-tokens.md`).

## Consecuencias
- Las sesiones largas dependen de `/corte` y de la compactación de pi.
- Una pregunta rápida de solo lectura necesita ahora un brief y un panel.
