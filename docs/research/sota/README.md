# Estado del arte

Qué hacen los mejores en cada tema, qué hace cloz-crew y qué cambio merece la pena probar. Un fichero por tema.

Solo para mejorar el flujo de cloz-crew: no se copia a otros proyectos, a su `AGENTS.md` ni a las skills que ellos cargan.

## Temas

| Tema | Cubre | Estado |
|---|---|---|
| [Harness, bucles y verificación](harness-bucles-verificacion.md) | Contratos, verificación, recuperación, mejora medida | Dos fuentes, ambas opinión; comprobación en sombra (2026-12-25) y etiquetas de fallo (2026-12-25) y propiedades tras un FAIL (2026-12-29) medidas y descartadas |
| [Evaluación de agentes](evaluacion-agentes.md) | Cómo saber si un cambio de prompt, modelo o flujo mejora algo | Papers leídos; bucle en marcha (2026-12-24) |
| Memoria | Qué guardar, caducidad, consolidación. Base: [DREAMING](../../DREAMING.md) | Sin investigar |
| [Orquestación multiagente](orquestacion-multiagente.md) | Cuándo gana un equipo a un agente solo; trabajo que no es código | Seis fuentes medidas, leídas en parte; prueba en marcha, encargo 1 de 3 (2026-12-29). Traspasos y colas, sin investigar |
| Interfaz humana | Atención, interrupciones, aprobaciones | Sin investigar |
| Modelos y coste | Elección de modelo por fase, caché, contexto | Sin investigar. Base: [primera llamada](../first-call-tokens.md) |
| Seguridad y aislamiento | Permisos, sandbox, inyección de instrucciones | Sin investigar |

## Reglas para el agente

1. Antes de proponer un cambio de flujo, lee el fichero del tema.
2. Al investigar, busca varias fuentes, con preferencia por código, papers y mediciones. Marca cada una como **medido** u **opinión**.
3. Cada afirmación sobre cloz lleva `fichero:línea` o «sin comprobar».
4. Cada tema tiene al menos una **apuesta loca**: un cambio que sustituya o borre una pieza central, aunque contradiga una decisión anterior. «Ya lo hacemos de otra forma» no basta para descartarla.
5. Lo loco es la idea, no la ejecución: cada apuesta dice cómo probarla en una rama, qué medir y qué resultado la mata.
6. El humano elige. Lo elegido pasa a [ROADMAP](../../ROADMAP.md); lo descartado se queda aquí con su motivo.

## Plantilla

`Fuentes` · `Qué dice el estado del arte` · `Qué hace cloz` · `Mejoras pequeñas` · `Apuestas locas` (idea, prueba, medida, qué la mata) · `Descartado` · `Sin comprobar`
