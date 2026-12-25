# Delegación: dos vías, un solo duplicado eliminado

Fecha: 2026-12-18 · Estado: sustituida por `2026-12-23-una-via-de-delegacion.md`

## Contexto
Pi carga tres superficies para lanzar sub-agentes:

| Herramienta | Origen | Qué es |
|-------------|--------|--------|
| `cloz-spawn` | este repo (`scripts/spawn.sh`) | Worker en panel herdr, atado a skill + ticket, con inbox, presupuesto y cola |
| `bg_delegate` | npm `pi-background-tasks` (`pi/bin/clozpi:9`) | Sub-agente de solo lectura, hereda la conversación, sin panel ni brief |
| `acp_delegate*` | npm `billion-context` | Sub-agente opaco en segundo plano, sin tickets ni presupuesto |

`cloz-spawn explore` (`profiles/explore.conf`, Haiku, con `bash` y `write`) cubre todo lo que cubre `bg_delegate`, pero cuesta un brief en `$CLOZ_DIR/briefs/<id>.md`, un panel nuevo y espera por inbox.

## Decisión
1. **`cloz-spawn`** para trabajo con ticket (implementar, verificar, revisar). Aquí lo visual y el control (`cloz-send`, presupuesto, cola) compensan el arranque.
2. **`bg_delegate`** para preguntas rápidas de solo lectura. Es la vía barata; `docs/ORCHESTRATE-REF.md:20` ya reparte los casos.
3. **`acp_delegate*` apagado.** Era el único duplicado puro. Se desactiva con `"pi": {"subagents": false}` en `~/.config/billion-context/billion-context.json`; `compress`/`decompress`/`acp_status` siguen activos.

## Por qué
- `bg_delegate` y `explore` solapan por diseño, no por error: la diferencia es el peso. Quitar `bg_delegate` obligaría a pasar toda pregunta pequeña por herdr.
- No hay evidencia de que haga falta una tercera vía más ligera.

## Consecuencias
- Requiere reiniciar pi y abrir sesión nueva para que `acp_delegate*` desaparezca.
- Copia previa de la config: `~/.config/billion-context/billion-context.json.bak`.
- Fuera de repo: el cambio vive en `~/.config`, no en `config/` ni `install.sh`; en otra máquina hay que repetirlo.

## Cuándo revisarla
Si `cloz-spawn explore` se usa a menudo para cosas pequeñas, buscar una vía más ligera (gentle-shell no revisado; solo aparece en `pi/bin/clozpi:3`).
