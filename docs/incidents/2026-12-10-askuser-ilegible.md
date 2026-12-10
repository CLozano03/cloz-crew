# Incidente: ask_user_question ilegible durante el grilling de cloz-plan

Contexto: sesión `cloz-orchestrate` en platform-packages (`~/.cloz-pi/agent/sessions/--home-cesar-tpf-projects-core-platform-packages--/2026-12-10T15-32-13-…jsonl`).

Observado:
- El humano reportó que el formulario "no se renderizaba" y que solo vio la respuesta vacía o `custom`; tuvo que pedir el desglose en texto.
- La primera pregunta de la misma sesión (3 preguntas con opciones cortas) **sí** se contestó con normalidad: el formulario se renderiza.
- La segunda llamada ("¿Apruebo este desglose?") metió los **6 tickets enteros (~700 caracteres) en la `description` de una opción**, sin ningún texto previo en el mensaje y sin `preview`.

Causa (verificada en el JSONL y en `pi/lib/vendor/gentle-pi/questionnaire/`):
- El esquema dice que `description` es "one-line explanation" pero no lo valida (`schema.ts`, `validate.ts`: solo limitan la etiqueta a 60 y el header a 16).
- `questionnaire-view.ts` envuelve la descripción en decenas de filas y solo recorta la zona de `preview` (que sí tiene scroll). La descripción larga empuja las opciones fuera de la terminal.
- Ni `cloz-orchestrate` ni `cloz-plan` decían dónde poner el contenido que el humano debe leer.
- NO confirmado: el aspecto exacto de la pantalla del humano (no hay captura). Se infiere de la estructura de la vista.

Arreglo:
1. `pi/lib/questionnaire-limits.ts` + llamada en `pi/extensions/ask-user-question.ts`: rechaza (`unreadable_form`) descripciones >160 y preguntas >240 caracteres, con un mensaje que dice qué hacer. Test: `pi/tests/questionnaire-limits.test.ts`.
2. Una guía más en `promptGuidelines` del tool.
3. `skills/cloz-orchestrate` sección "Forms" y `skills/cloz-plan` paso 3b: el contenido va como texto antes del formulario; el formulario lleva opciones cortas.
4. Plan B: si el humano dice que no ve el formulario, se repite la pregunta en texto plano (única excepción a "never ask in prose"; también en `AGENTS.md`).

No cubierto: un formulario con muchas preguntas de texto corto que aun así no quepa en una terminal pequeña. Pendiente de ver si ocurre.
