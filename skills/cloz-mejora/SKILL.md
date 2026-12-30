---
name: cloz-mejora
description: Empezar una sesión para corregir cosas que no funcionan bien en el flujo de cloz-crew. Usar solo cuando el humano la llama.
disable-model-invocation: true
---

# Mejorar el flujo de Cloz

El humano quiere corregir el flujo, una cosa por sesión.

1. Busca qué está ideado pero no funciona bien: `docs/ROADMAP.md`, `docs/research/sota/`, "Known limits" (`README.md`, `docs/GATES.md`) y `$(dirname "$(cloz-dream memory)")/human-topics.md`.
2. Comprueba en el código y en `git log` que cada fallo siga vivo. Cita `fichero:línea` o di "sin comprobar".
3. Pregunta con `ask_user_question` cuál corregir: hasta 4, la recomendada primero, e incluye una opción atrevida (borrar o sustituir una pieza) con una prueba barata.
4. Si el humano ya dijo qué corregir, salta los pasos 1 y 3.
5. Corrígelo: si es pequeño, tú con `cloz-small`; si no, `/skill:cloz-orchestrate`.
6. Prueba que ha mejorado, di en pocas líneas qué cambió y actualiza la nota o doc donde estaba anotado.
