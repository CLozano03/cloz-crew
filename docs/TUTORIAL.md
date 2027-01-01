# Tutorial: cómo se usa Cloz Crew

Para quien no sabe todavía cómo se usa. Se hace en ~30 minutos, y la parte 3 es una práctica **segura**: no arranca agentes reales ni toca tus proyectos. Referencias: [GUIDE.md](GUIDE.md) (el detalle) y [REFERENCE.md](REFERENCE.md) (formatos y errores).

Hay una versión guiada: dile a clozpi `/skill:cloz-tutorial`. Es un tour: el tutor ejecuta cada comando en un sandbox, te explica la salida línea a línea, y al final de cada lección te deja elegir el ritmo (siguiente / explica más / otro ejemplo / probar algo tuyo). No te hace preguntas salvo que pidas "ponme a prueba". Guarda tu progreso (`cloz-tutorial progress`) y puedes decir `estado`, `repite`, `salta a N` o `salir`. Todo corre en un sandbox propio (`cloz-tutorial setup|run|scenario|clean`): no lanza agentes reales ni toca tus proyectos.

## 1. La idea en un minuto

Tú hablas con **un solo agente**, el orquestador. Él no escribe código: planifica y reparte el trabajo a **workers**, cada uno en su panel de herdr con **una skill y un ticket**.

```
tú ──idea──▶ ORQUESTADOR ──ticket──▶ worker 01 ─┐
              (clozpi)     ──ticket──▶ worker 02 ─┼─ reportes cortos ─▶ ORQUESTADOR ──resumen──▶ tú
                                                  ┘
              si un worker duda: abre una DECISIÓN ──────────────────────────────▶ formulario para ti
```

Piezas:

| Pieza | Qué es | Dónde está |
|---|---|---|
| Orquestador | El agente con el que hablas (`clozpi`, dentro de herdr) | tu terminal |
| Worker | Agente desechable con una skill y un ticket | panel del tab `worker-<perfil>` |
| Ticket | Archivo con una tarea que un extraño podría ejecutar solo | `.scratch/<feature>/issues/NN-*.md` |
| Reporte | Lo que el worker deja al terminar (`STATUS: DONE/FAIL/BLOCKED`) | `$CLOZ_DIR/inbox/<id>.md` |
| Decisión | Una pregunta para ti, con opciones y una recomendada | `~/.local/state/cloz/decisions/` |
| Estado | Todo lo anterior vive **fuera** de tu repo | `~/.local/state/cloz/` |

## 2. Tu papel (lo que haces tú y lo que no)

**Haces tú:**
1. Escribir la idea: `/skill:cloz-orchestrate "añade X"`.
2. Contestar los formularios (`ask_user_question`). Es tu única obligación.
3. Leer el resumen de 3 líneas y decir "adelante" o corregir.

**No haces tú:** crear tickets, lanzar workers, leer reportes, copiar rutas. Si te encuentras haciéndolo a mano, algo falló (ver sección 6).

Requisitos: haber corrido `~/cloz-crew/install.sh` una vez, tener `herdr`, y empezar `clozpi` **dentro de herdr** (`HERDR_ENV=1`). Comprueba el estado con:

```bash
cloz-start      # solo lee: presupuesto, cola, decisiones pendientes, agentes vivos
```

## 3. Práctica segura (sandbox, ~15 min)

Todo en un repo y un estado temporales. No necesita herdr. Copia y pega bloque a bloque.

### 3.1 Preparar el sandbox

```bash
export CLOZ_HOME=$(mktemp -d)          # estado de cloz aislado
cd "$(mktemp -d)" && git init -q       # un repo vacío cualquiera
mkdir -p .scratch/demo/issues
```

Mientras no cierres esta terminal, nada de lo siguiente toca tu trabajo real.

### 3.2 La puerta de tickets (`cloz-ticket-check`)

Un worker solo ejecuta tickets que vengan de `cloz-tickets` (dentro de `/skill:cloz-plan`). Un ticket válido tiene: estar en `.scratch/<feature>/issues/NN-*.md`, una línea `Blocked by`, al menos un criterio `- [ ]`, un `spec.md` junto a `issues/` y la aprobación humana de `spec` y `tickets` (`.scratch/<feature>/.approved`, que escribe `cloz-phase approve`).

Crea un ticket **malo** (sin `Blocked by`) y uno **bueno**:

```bash
printf '# 01: login\n\n- [ ] el usuario entra\n' > .scratch/demo/issues/01-login.md
cloz-ticket-check .scratch/demo/issues ; echo "código: $?"
```

Verás `no spec.md next to issues/`, `spec/tickets not approved` y `no 'Blocked by' line (declare edges, ...)`, y `código: 6`. Ese 6 es el mismo que `cloz-spawn` devuelve si el orquestador intenta lanzar un ticket inventado. Ahora arréglalo y añade dos más con dependencias:

```bash
touch .scratch/demo/spec.md                        # el spec (aquí vacío, solo para el sandbox)
printf 'spec\ntickets\n' > .scratch/demo/.approved   # en real: `cloz-phase approve spec|tickets`, tras tu OK
cd .scratch/demo/issues
printf '# 01: login\n\n**Blocked by:** None (can start immediately)\n\n- [ ] el usuario entra\n' > 01-login.md
printf '# 02: perfil\n\n**Blocked by:** 01\n\n- [ ] ve su perfil\n' > 02-perfil.md
printf '# 03: avatar\n\n**Blocked by:** 01, 02\n\n- [ ] sube foto\n' > 03-avatar.md
cd ../../..
cloz-ticket-check .scratch/demo/issues ; echo "código: $?"     # ahora 0
```

### 3.3 El resumen que lees tú (`cloz-status`)

```bash
cloz-status
```

Salida esperada:

```
Estado: 0/3 listos · 2 esperando (02, 03)
Siguiente: lanzar 01 (cloz-spawn)
```

Léelo así: `Estado` = cuántos tickets están terminados y qué pasa con el resto; `Siguiente` = lo que el orquestador hará. `Necesito de ti` solo aparece si hay algo que decidas tú.

Simula que el worker 01 termina. Un worker se asocia a su ticket por el nombre del archivo (lo recomendado), el número `NN` o `tNN`; aquí usamos el nombre.

```bash
. "$(dirname "$(readlink -f "$(command -v cloz-status)")")/lib.sh"   # define $CLOZ_DIR igual que los scripts
printf 'STATUS: DONE\nCHANGED: src/login.ts\nCHECKS: npm test -> ok\n' > "$CLOZ_DIR/inbox/01-login.md"
cloz-status
```

```
Estado: 1/3 listos · 1 esperando (03)
Siguiente: lanzar 02 (cloz-spawn)
```

El 01 está hecho, así que el 02 queda libre (`READY`) y el 03 sigue esperando al 02. Prueba también:

```bash
cloz-status --detail     # una línea por ticket: estado, worker y bloqueos
cloz-status --json       # lo mismo, para programas
cloz-status --changed    # imprime solo si el resumen cambió; repítelo y no dirá nada
```

`--detail` muestra algo así:

```
01-login   DONE     01-login
02-perfil  READY    -         blocked-by: 01
03-avatar  WAITING  -         blocked-by: 01 02
```

Simula un fallo para ver cómo te avisa:

```bash
printf 'STATUS: FAIL\nNOTES: el test de avatar rompe\n' > "$CLOZ_DIR/inbox/02-perfil.md"
cloz-status
```

```
Estado: 1/3 listos · 1 fallidos (02) · 1 esperando (03)
Necesito de ti: fallidos 02
Siguiente: nada que lanzar: se necesita tu respuesta arriba
```

`Necesito de ti` es lo único que te pide actuar.

### 3.4 Una decisión (cómo te preguntan los workers)

Si un worker tiene que elegir entre dos caminos **no adivina**: abre una decisión.

```bash
id=$(cloz-decide new --from demo --title "¿Login con email o con SSO?" \
  --ctx "El ticket no lo dice." --opt "A: email" --opt "B: SSO" --rec A --urgency now)
cloz-decide list
cloz-status          # ahora añade: "Necesito de ti: 1 decisión(es) abierta(s) (1 urgente); fallidos 02"
cloz-decide answer "$id" "A: es lo más simple"
cloz-decide show "$id" | tail -5
```

En el uso real **tú no tecleas esto**: el orquestador te presenta un formulario con las opciones y la recomendada, tú eliges, y él ejecuta `cloz-decide answer` y avisa al worker.

### 3.5 Limpiar

```bash
cd ~ ; unset CLOZ_HOME                 # y borra los directorios temporales si quieres
```

## 4. El flujo real, paso a paso

1. **Abre clozpi dentro de herdr** y escribe `/skill:cloz-orchestrate "añade X"`.
2. **Planificación** (`/skill:cloz-plan`). El orquestador te entrevista (`cloz-grill-to-learn`), escribe el spec (`cloz-spec`) y propone los tickets (`cloz-tickets`). Ves el spec y el desglose impresos y apruebas cada uno en un formulario (`cloz-phase approve`). Después comprueba con `cloz-ticket-check` y te pregunta qué tickets libres lanzar. Si te pregunta en texto normal, es un fallo: ver sección 6.
3. **Lanzamiento.** Lanza los tickets libres con `cloz-spawn <perfil> <skill> <id> <ticket>`. Cada worker aparece como un panel en el tab `worker-<perfil>`. Tú no tienes que mirarlos.
4. **Espera sin bloquear.** En clozpi los reportes le llegan solos al orquestador (extensión `crew-inbox`). El panel del worker que ha reportado se cierra solo (si lo estás mirando, espera a que salgas). Si un worker calla 20 minutos se le pregunta dos veces y luego te llega una decisión; con el orquestador cerrado esto solo ocurre si activaste `cloz-heartbeat on`.
5. **Decisiones.** Si un worker duda abre una decisión y aparece un formulario. Tu respuesta se guarda y le llega si sigue vivo; si ya cerró, el orquestador lo relanza. Un reporte `FAIL` o `BLOCKED` también te llega como formulario (reintentar, hacerlo directo o abandonar). Una decisión sin contestar caduca (las urgentes, `now`, no) y a los 3 días de crearse se archiva como «sin respuesta» (`cloz-decide list --all` la muestra); las que traen respuesta por defecto no se archivan.
6. **Revisión y merge.** Un ticket `DONE` queda `IN REVIEW`: otro worker lo revisa y **no se mezcla** en la rama `feat/<feature>` hasta que la revisión diga `DONE`; sus dependientes esperan. No se revisan los perfiles con `AUTO_REVIEW=0` (docs, explore, tidy...) ni los tickets con `**Review:** no (motivo)` (salvo que el reporte traiga una línea `RISK:`): su trabajo se mezcla directamente. Si la revisión falla, se lanza **una** corrección sin preguntarte; si también falla, decides tú (corregir, aceptar o abandonar). Un conflicto al mezclar también te llega como pregunta.
7. **Cierre.** Con todos los tickets `DONE`, el orquestador corre `/code-review`, pone al día la documentación si la spec cambió algo que se usa (`cloz-update-docs`) y te da un reporte de ≤10 líneas. Pasar `feat/<feature>` a tu rama base lo decides tú.

Perfiles (qué modelo usa cada worker): `cloz-profiles list`. Regla: el más barato que sirva.

**¿Y si no es código?** Para investigar algo en la web no hacen falta spec ni tickets: pídeselo al orquestador, que lanza un worker `research` con un encargo corto. Otro worker abre después las fuentes y comprueba que digan lo que afirma el informe. Sirve cualquier carpeta con `git init`. Detalles y límites: [guía](GUIDE.md#research-profile-web-research-work-that-is-not-code) (inglés).

## 5. Presupuesto y cola

Si el uso del plan de Claude está alto, o se supera el cupo de lanzamientos (por hora, por día o a la vez), `cloz-spawn` pone el worker en cola (código 4) y el orquestador te pregunta si esperar, subir el límite o hacerlo directamente. Con un orquestador abierto la cola se lanza sola cuando hay hueco. Verla: `cloz-spawn --queue`; lanzarla a mano: `cloz-spawn --drain`. Límites en `~/.config/cloz/budget.conf`.

Tras reiniciar el equipo o perderte: `cloz-start`.

## 6. Cuando algo sale mal

| Síntoma | Causa probable | Qué haces |
|---|---|---|
| No ves el formulario o ves un formulario ilegible | Contenido largo dentro del formulario | Dile "no veo el formulario": preguntará en texto plano. La herramienta ya rechaza descripciones largas |
| El orquestador te pregunta en texto normal | Se saltó la regla de `ask_user_question` | Dile "usa ask_user_question" |
| `cloz-spawn` sale con código 6 | El ticket no es válido o no viene de `cloz-tickets` | `cloz-ticket-check <ticket>` te dice por qué; pide `/skill:cloz-plan` |
| El resumen dice "esperando" pero el worker corre | El `task-id` del spawn no coincide con el ticket | Usa el nombre completo del ticket (o `NN`/`tNN`) como id |
| Jira no se mueve | Sin `CLOZ_JIRA_PROJECT` está apagado | Ponlo en `~/.config/cloz/jira.conf`; `cloz-jira sync` dice si hubo sprint (`(sprint N)` o `(no sprint: ...)`) |
| `cloz-status` o `cloz-ticket-check` sin argumento | Varias features en el repo | Usan la más reciente y avisan por stderr; fija otra con `CLOZ_FEATURE=<nombre>` |
| Un ticket reintentado sigue en `fallidos` | El reporte viejo sigue en `inbox/` | Al relanzar el mismo id, `cloz-spawn` lo mueve a `$CLOZ_DIR/archive/` |
| El orquestador te habla demasiado | Las reglas anti-saturación son de prosa | Pídele "solo `cloz-status`"; ver `skills/cloz-orchestrate/SKILL.md` |
| clozpi te pide confirmar un `rm` | No se confirman los `rm` de cosas temporales (`/tmp`, `/var/tmp`, `/dev/shm`) o regenerables (`node_modules`, `dist`, `build`, cachés salvo `~/.cache`, informes de test); un `rm` suelto tampoco dentro de cwd | Define `CLOZ_RM_SAFE` (reemplaza la lista por defecto) antes de arrancar clozpi (ver `docs/GUIDE.md` §9) |
| Claude Code pregunta por un "external directory" | El directorio no está permitido | Añádelo a `~/.config/cloz/claude-dirs.json` y ejecuta `cloz-claude-dirs` (los repos git de `~` ya entran) |
| clozpi bloquea un `sleep` largo | `guard` no deja dormir 30 s o más en primer plano | Usa `bg_run`; avisa al terminar. Un worker sin `bg_run` ejecuta el comando directamente o espera en pasos de `sleep 20` |
| `not inside herdr` | clozpi no está dentro de herdr | Arranca herdr primero (`HERDR_ENV` debe ser `1`) |
| `command not found: cloz-...` | Falta instalar | `~/cloz-crew/install.sh` |

## 7. Mapa de comandos

| Quiero... | Comando |
|---|---|
| Ver dónde estoy | `cloz-start` |
| Resumen de una feature | `cloz-status [dir] [--detail\|--json\|--changed]` |
| Comprobar tickets | `cloz-ticket-check <archivo\|dir>` |
| Ver decisiones abiertas | `cloz-decide list` / `show <id>` / `answer <id> "<texto>"` |
| Ver perfiles | `cloz-profiles list` |
| Investigar en la web | `cloz-spawn research research <id> <encargo.md>` |
| Ver presupuesto | `cloz-budget` |
| Ver / lanzar la cola | `cloz-spawn --queue` / `--drain` |
| Vigilar workers callados con el orquestador cerrado | `cloz-heartbeat on` / `off` / `status` |
| Ver el panel web | `cloz-web` |
| Lanzar o esperar workers | `cloz-spawn`, `cloz-await`, `cloz-send` (los usa el orquestador; tú solo si depuras) |

## 8. Lo que no está verificado

- La práctica de la sección 3 está probada en un sandbox.
- Que el modelo siga `/skill:cloz-plan` leyendo las skills por ruta depende de su obediencia. La puerta de `cloz-spawn` garantiza la **forma** del ticket, no que haya habido grill ni spec.
- Las reglas de "hablar poco" del orquestador son texto; solo `cloz-status` es determinista.
