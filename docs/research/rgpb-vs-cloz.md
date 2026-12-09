# rgpb-sistema vs cloz-crew: qué aprender

Estado: investigación, sin decisiones tomadas salvo donde se indica. Fuente: `rgpb-sistema/` (copia del sistema de Rubén).

Leído: `README.md`, `COMO-TRABAJAMOS.md`, skills `rgpb-orquestador`, `rgpb-revisores`, `rgpb-vigilancias`, `rgpb-abrir-tarea`,
`hooks/rgpb-solo-orquestador-envia.sh`, `tablero.py`, `recoger.py`, `lib/sesiones.py`, `pulso/pulso-tic.sh`, `pulso/lanzar.sh`,
`pulso/vigencia.py`, `pulso/vigilar.py`, `pulso/vigilar-subagente.md`, `periodicas/_lib.sh`, `periodicas/lanzar.sh`,
`periodicas/ops-fresco.sh`, `periodicas/vigilancias.py`, `periodicas/estado.py`.
No leído: `panel/generar.py` (1030 líneas), `periodicas/android-vs-hetzner.py`, el resto de scripts periódicos, los `.service`/`.timer`,
las skills `ecc/` (de dominio) y el resto de skills `rgpb-*`.

## 1. Cómo es rgpb

**Roles.** Sesiones de larga vida con permisos y prohibiciones explícitos:
- **Orquestador:** único que habla con Rubén y único que envía mensajes a personas.
- **Pulso:** sesión Sonnet que despierta cada 10 min, recoge, y propone en `por-triar.md`. No decide ni mueve tareas, solo marca.
- **Periódicas:** scripts de systemd.
- **Cerebros:** sesiones tmux con una tarea grande cada una.
- **Consultas:** solo lectura. **Panel:** vista de git regenerada cada 2 min.

**Estado en git, en ficheros planos.** `tablero.md` (índice), `tareas/<id>.md` (hoja: Acordado, Bitácora, Bloqueo, Verificación,
Producción), `por-triar.md`, `por-enviar.md`, `vigilancias.md`, `relevo.md`. `tablero.py` mueve filas.

**Ciclo de una tarea.** Pulso recoge → `/triar` → `/abrir-tarea` (encuesta; subagente si es 1 repo, sin contrato y <45 min, si no
cerebro) → construir hasta `dev` → verificar → tren nocturno a producción → vigilancias.

**Mensajes entre sesiones.** Una línea: `<tarea> · EMPIEZO | SIGO | ESPERO | BORRADOR | TERMINADA`. Lo largo va a la hoja.

## 2. Qué enseña el código (lo que el README no dice)

### 2.1 «El LLM juzga, el script escribe» (`vigencia.py`, `vigilar.py`)
Cada pase tiene dos subcomandos: `candidatos`/`ronda` y `aplicar`.
1. El script calcula señales baratas, elige qué toca revisar y **limita el número** (`--max 12`, `--max-slack 6`, `--max-sub 3`, `--max-dia 30`).
2. El modelo recibe solo eso y devuelve **JSONL de veredictos** (`{"clave", "veredicto": vivo|resuelto|superado, "evidencia"}`).
3. El script **aplica** de forma determinista: worktree desechable desde `origin/main`, commit por ruta explícita, push con 5 reintentos.

El modelo nunca escribe estado. Y solo **marca** (`→ ya resuelto · evidencia`): nunca mueve, cierra ni borra. La decisión es del humano.

### 2.2 Recogida mecánica antes del modelo (`recoger.py`)
Todo lo que no requiere entender (git, inbox, tren, merge-state de PR, `tablero.py check`) se junta **sin LLM** en 60-90 líneas.
Guarda un cursor («pulso anterior») para dar solo lo nuevo. El modelo solo lee lo que exige comprensión (Slack, vigilancias).

### 2.3 Vigilancias tipadas (`vigilar.py`)
Cada vigilancia declara `Tipo` (`script|subagente|humano`) y `Frecuencia` (`15m|1h|6h|diaria|evento`). Las de tipo `script` llevan
un comando de una lista blanca de solo lectura y dos regex (`OK si`, `Termina si`). Salida del script: exit≠0 → NO_COMPROBADA;
`Termina si` → TERMINA; `OK si` → OK; otro → FALLA. Sin ventana de tren (02-05Z) no se comprueba nada.
El prompt del subagente (`vigilar-subagente.md`) tiene reglas duras y una **sola línea JSON de salida**; distingue *evento que llega*
(no es FALLA) de *problema real*, y prefiere `NO_COMPROBADA` a inventar un OK.

### 2.4 Sesión persistente dirigida por temporizador (`pulso-tic.sh`)
Cada 10 min: si no hay ventana tmux, la abre; si `claude` no cuelga del pane, la reabre; si hay una vuelta en curso (`vuelta.json` con
`inicio/fin`, <12 min) no hace nada; reinicio diario para limpiar contexto; si no, `tmux send-keys '/rgpb-pulso vuelta'`.
Es un **watchdog con cuatro casos** y estado en un JSON. En herdr esto se simplifica: `herdr agent prompt` sustituye a `send-keys`
y `agent_status` a mirar el árbol de procesos.

### 2.5 Los temporizadores no dependen del checkout compartido (`ops-fresco.sh`)
Incidente 26-29/11: el checkout compartido quedó detached y `pull --ff-only` fallaba, y los timers trabajaron con datos viejos.
Solución: una **copia privada** (worktree detached) reseteada a `origin/main` con `flock` antes de cada ejecución. Si falla, escribe un
`.error` que el panel pinta y **no ejecuta** el script. El estado local (no versionado) va a otro sitio. Lección general: lo que corre
solo no debe leer un árbol que un humano también toca.

### 2.6 Plomería compartida (`_lib.sh`, `estado.py`)
- `claude_p <model> <effort> <timeout> <prompt> <cwd> <allowedTools>` con `--no-session-persistence` y herramientas mínimas.
- `wt_open`/`wt_commit`: worktree desechable + commit por ruta + rebase y push en bucle.
- `estado.py`: actualización atómica de un JSON con `flock`.

### 2.7 El tablero en Markdown es caro de mantener (`tablero.py`, 219 líneas)
Parsea tablas Markdown por columnas, con reglas como «`mover` conserva `Cerebro` y `Ahora` si pasas solo el número de celdas antiguo y las
descarta si la tabla destino no las tiene». Hay un `check` que verifica el número de columnas de cada fila. Es evidencia de que usar tablas
como base de datos obliga a escribir un parser frágil y un validador. Además `panel/generar.py` (1030 líneas) existe solo para pintarlo.

### 2.8 Permisos por hook (`rgpb-solo-orquestador-envia.sh`)
PreToolUse que decide por **identidad de la sesión** (nombre de ventana tmux) y por una variable de entorno de escape
(`RGPB_SLACK_OK=1`). Si deniega, la razón explica **qué hacer en su lugar** (dejar borrador en `por-enviar.md` y avisar con una línea).
Además hay listas `--allowedTools`/`--disallowedTools` en el arranque de cada sesión.

## 3. Cloz-crew hoy (resumen)

Núcleo: workers de un solo uso con una skill y un ticket, reporte ≤15 líneas, perfiles baratos, presupuesto y cuotas, cola de spawns,
decisiones globales con caducidad, herdr como multiplexor. Tras mirar `scripts/` y `REFERENCE.md`, **varias cosas que rgpb resuelve con
tmux/systemd ya las da herdr o ya existen en cloz**:

| Idea de rgpb | Equivalente en cloz hoy | Hueco real |
|---|---|---|
| Ventanas tmux + `send-keys` | herdr: panes, `agent prompt`, `agent wait`, `agent_status` | ninguno |
| Cupo de subagentes (`max-sub`, `max-dia`) | `cloz-quota` (`MAX_SPAWN_HOUR/DAY`, `MAX_CONCURRENT`) + cola `cloz-queue` | ninguno |
| Decisiones pendientes para el humano | `cloz-decide` (urgencia, `--expires`, `--supersedes`, `sweep`) | más completo que rgpb |
| `relevo.md` / arranque tras reinicio | `cloz-start` (briefing de solo lectura) + `journal.md` | `journal.md` sin dueño claro; no hay estado por ticket |
| Latido (24 h sin señal) | `cloz-await` con timeout, `agent gone`, re-chequeo de presupuesto | solo mientras alguien espera; no hay vigilancia fuera de `await` |
| Panel | herdr + clozpi topbar/usage | sin vista de tickets |
| Hook de permisos | reglas en skills y `config/` allow rules | **no hay enforcement por rol** |
| Revisores automáticos | `/code-review` manual al final; perfiles `review`/`verify` | **no se lanzan solos** |
| Línea de estado `EMPIEZO/SIGO/…` | solo reporte final en `inbox/<id>.md` | **no hay progreso intermedio** |
| Estado de tareas | `inbox/` (informes), `.scratch/<feature>/issues/` (specs), `queue/`, `spawns.jsonl`, `decisions/`, `journal.md` | **repartido en 6 sitios, sin vista única** |

## 4. Propuestas

Orden por valor/esfuerzo. «Hecho por herdr» = no hace falta.

| # | Idea | Para cloz | Esfuerzo | Estado |
|---|---|---|---|---|
| 1 | Permisos por rol con hook | Rol del worker (`CLOZ_ROLE`, id de agente) puesto por `cloz-spawn`; el perfil declara `deny=push,send,merge`; un hook PreToolUse lo hace cumplir y su mensaje de rechazo dice qué hacer en su lugar. Para workers pi hay que comprobar si clozpi permite hooks/extensiones. | Bajo | Propuesta |
| 2 | Revisores automáticos con regla de silencio | Disparados por evento: tras `DONE` de un ticket y antes del cierre. OK = una línea; solo FAIL llega al humano. | Medio | Propuesta |
| 3 | Estado por ticket y vista de tablero | Ver sección 5. | Medio | **En afinado** |
| 4 | Línea de estado intermedia | `EMPIEZO/SIGO/ESPERO` como línea que el worker escribe en su ticket/estado; `cloz-await` la muestra. Depende de 3. | Bajo | Propuesta |
| 5 | Modo trabajando/fuera | Interruptor `cloz-mode`; en «fuera», techo declarado y decisiones a `cloz-decide`; resumen ≤10 líneas al volver. | Medio | Propuesta |
| 6 | Vigilancia posterior al worker | Patrón `candidatos → veredictos JSONL → aplicar`, con scripts primero y subagente con cupo. Para CI, regresiones, tickets sin señal. Modelos de decisión: ver sección 6. | Alto | Propuesta |
| 7 | Triaje en tandas | Cola de ideas + encuesta con `cloz-decide` (`--kind`, `--why`, `--example`; agrupar las `stale`). Modelos de decisión: ver sección 6. | Medio | Propuesta |
| 8 | Sesión persistente («cerebro») para trabajo largo | Hoy solo hay workers efímeros. | Alto | Propuesta |
| 9 | Latido fuera de `await` | Barrido que detecte tickets vivos sin señal y pregunte con `cloz-send`. | Bajo | Propuesta |

Patrones del código (2.1, 2.2, 2.5, 2.6) a copiar sin más: **el modelo no escribe estado; recogida mecánica con cursor; límites por pase;
los timers no dependen de un árbol que toca un humano**.

**No traer:** Slack, tren nocturno, matriz 🟡/🔴, piedras, `DECISIONES.md`, panel web, skills `ecc/`, el modelo de ventanas tmux por nombre.

**Riesgo:** rgpb ha crecido por parches (skills v4.7, cabeceras con historial de fechas). Copiar mecanismos, no excepciones.

## 5. Punto 3 en detalle: estado por ticket

### Qué hace rgpb
Una **tabla global** (`tablero.md`) como índice + una **hoja por tarea** + un script de único escritor (`tablero.py`) + un panel que lo pinta.
Vive en git porque hay varias máquinas y varias personas.

### Por qué no copiarlo tal cual
- Cloz ya tiene tickets (`.scratch/<feature>/issues/NN.md`) y su estado fuera del repo (`$CLOZ_DIR`). Una hoja nueva duplicaría el ticket.
- Una tabla Markdown editada por script exige parser, `check` y reglas de columnas (2.7).
- En rgpb hay un escritor único porque hay un push a `main` en bucle. Cloz tiene una sola máquina y no necesita git para esto.
- Una bitácora que crece dentro del fichero que el worker lee rompe la regla «un ticket por path, contexto mínimo».

### Propuesta de partida (a afinar)
**El tablero es una vista derivada, no un almacén.**
- Fuente de verdad: un fichero **por ticket** en `$CLOZ_DIR/tickets/<id>.md` con frontmatter (`status`, `profile`, `blocked_by`, `agent`,
  `updated`, `waiting_on`) y secciones `Bitácora` (solo se añade) y `Bloqueo`.
- El ticket de spec (`.scratch/.../NN.md`) queda **inmutable**; el worker lee solo eso.
- Cada escritor toca **solo su fichero**: el worker añade líneas de estado al suyo; el orquestador cambia `status`.
- `cloz-board` **genera** la vista (tabla de Markdown o salida de terminal) leyendo los ficheros. No hay parser de tablas ni `check`.
- `cloz-start` y `cloz-await` leen de ahí. `inbox/`, `queue/`, `spawns.jsonl` y `decisions/` se **referencian** desde el ticket, no se sustituyen.

### Preguntas abiertas
1. ¿Qué problema debe resolver? (retomar tras reinicio, ver progreso en vivo, traspasar entre sesiones, auditoría).
2. ¿Dónde vive el estado? (fuera del repo, en el repo ignorado por git, o en el repo versionado).
3. ¿Se une al ticket de spec o es un fichero aparte?
4. ¿Quién puede escribirlo? (solo orquestador, o también workers en su propio fichero).
5. ¿Alcance? (por feature, por proyecto, o global entre proyectos).

### Decisiones (afinado con el usuario)
- **Problema:** retomar tras reinicio o `/clear`, ver progreso en vivo, y traspaso entre sesiones.
- **Ubicación:** fuera del repo, en `$CLOZ_DIR`.
- **Relación con el spec:** fichero aparte; el spec queda inmutable.
- **Escritores:** cada worker escribe su bitácora y el orquestador el `status`.

**Tensión por resolver:** traspaso entre *sesiones de la misma máquina* funciona con `$CLOZ_DIR`. Traspaso entre *personas o máquinas* no, porque
`$CLOZ_DIR` es local. Si hace falta, se añadiría un `cloz-board --export` a un Markdown que se pueda commitear, sin convertirlo en fuente de verdad.

## 6. Modelos de decisión (Jev y similares)

Fuente: `docs/models.md#use-decision-models`, `docs/codemode.md#classify` y `examples/extensions/jev-router.ts` de pi;
README de `feder-cr/jev` y `nokia-applied-research/AnyJev`. Estado: **comprobado en la documentación, no probado con datos de cloz.**

### Qué son
Modelos que no conversan: reciben un JSON de estado y preguntas tipadas (`bool`, elección, puntuación) y devuelven **probabilidades**.
Sirven para clasificar, no para redactar ni razonar largo.

### Qué ofrece pi hoy
| Proveedor | Modelos | Autenticación |
|---|---|---|
| `typesafe` | `jev-latest` | `TYPESAFE_API_KEY` (sin coste en catálogo) |
| `openrouter` | `typesafe/jev-1.13`, `jev-1.14`, `cloudflare/clef`, `clef-flash`, `clef-omni` | `OPENROUTER_API_KEY` o `/login` |
| `cloudflare-workers-ai` | `typesafe/jev`, `clef*` | `CLOUDFLARE_API_KEY` + `CLOUDFLARE_ACCOUNT_ID` |
| `opencode` / `opencode-go` | `jev-1.13`, `jev-1.13-free`, `jev-1.14`, `gemini-decision-1`, `gpt-6-luna-decision` | `OPENCODE_API_KEY` (solo texto) |
| `github-copilot` | `gpt-6-luna-decisions`, `microsoft-decision-1` | `/login`; según plan |
| `baseten` | `bison`, `groundhog`, `elephant-9b`, `mammoth-27b`, `joey-2b` | `BASETEN_API_KEY` |
| `openai` | GPT-6 Luna (Decisions API) | API key (no vale el login de ChatGPT) |
| local | `jevos` (`feder-cr/jev`): binario en CPU, endpoint `/v1/systemone`, 28-130 ms | ninguna |

Cómo se llaman: desde un script con `codemode` (`"defaultTools": ["+codemode"]` en settings; no aparecen en `/model`) con
`models.classify(model, { state, questions })`, o desde una **extensión** con `ctx.modelRegistry.classify()`, sin codemode.
El uso cuenta en el coste de la sesión.

### Hallazgos relevantes para cloz
1. **`jev-router.ts` ya hace algo parecido a nuestro reparto de perfiles**: Jev puntúa la complejidad del primer mensaje y enruta a un modelo
   fuerte o barato. Es el equivalente a la regla de rgpb «subagente si 1 repo, sin contrato y <45 min» y a elegir `explore`/`implement`.
2. **Las probabilidades permiten umbrales**: por encima se marca solo, por debajo va a la encuesta del humano.
3. Hay una variante gratuita (`opencode/jev-1.13-free`) y una local (jevos); no hace falta cuenta de pago para probar.
4. En este equipo hay una variable `OPENCODE_ZEN_API_KEY`, pero la doc pide `OPENCODE_API_KEY`: **no está claro que pi la reconozca**. Sin comprobar.

### Dónde se usaría (y dónde no)
| Caso | Script | Decision model |
|---|---|---|
| Decisión obsoleta por worker muerto o ticket `DONE` | **Sí, primero** | No hace falta |
| Decisión obsoleta por otra vía (bloqueo resuelto sin aviso) | No puede | Candidato: estado = decisión + última línea de bitácora |
| Triaje (`tarea / amplía X / ruido`) | No | Candidato |
| Elegir perfil por complejidad del ticket | Reglas simples | Candidato (como `jev-router.ts`) |
| Vigilancia con juicio | Solo si hay comando fijo | Candidato, con umbral |

### Lo que falta comprobar
- **Precisión con nuestro texto.** El benchmark de jevos mide políticas, fraude y patentes, no decisiones de desarrollo. Hay un riesgo claro
  de que la precisión sea peor en tickets y bitácoras.
- `~/.local/state/cloz/decisions/done` está **vacío**: no hay datos reales para evaluar. Hace falta generar o etiquetar a mano ~30 casos
  (decisión + estado → «sigue pendiente» sí/no) antes de fiarse.
- Qué modelo conviene (Jev, Clef, Luna Decision) por coste y latencia con las claves disponibles.

### Decisión provisional
Primero script, sin modelo. Si quedan casos que el script no ve, probar un decision model con un conjunto pequeño etiquetado y un umbral
conservador (marcar, nunca cerrar). Mientras no haya datos propios, no se recomienda en firme.
