# Dreaming: memoria fuera de banda

Un job aparte lee muchas sesiones juntas, busca lo que se repite y propone cambios a la memoria del proyecto. Un humano aprueba cada cambio.

- Origen: charla de Lamis Mukta, *Learning while you sleep* ([video](https://www.youtube.com/watch?v=tTcxVv8HHNw), AI Native DevCon, 2026). Ante discrepancia gana el video. Ideas base: empezar simple; memoria en ficheros Markdown con índice; dreaming mira muchas transcripciones (también llamadas a tools) con presupuesto propio y propone con evidencia; un humano acepta; versionado, concurrencia, permisos y poda.
- Código: `scripts/dream.sh` (comando `cloz-dream`). Skill del worker: `skills/cloz-dream/SKILL.md`. Test: `tests/dream.test.sh`.

## Estado

| Pieza | Estado |
|---|---|
| `due`, `collect`, `spawn`, `approve`, `apply`, `memory` | Implementado (commits `28258f7`, `7d5db46`) |
| Aviso `DREAM DUE` en `cloz-start` | Implementado (`scripts/start.sh`); apunta a la instalación del timer |
| Ejecución real de un dream | Funciona desde el timer: `log.tsv` de este repo con parches `pending` (23 a 25-dic) |
| `run` headless + units systemd (A1) | Implementado: `dream.sh run`, `deploy/cloz-dream@.{service,timer}`; timers instalados en dos repos |
| Digest con correcciones humanas (B1) | Implementado (heurística de palabras clave) |
| Memoria con índice `memory/` (B2) | Implementado: `INDEX.md` fuera del repo, línea en `AGENTS.md`, skill y brief actualizados |
| Registro `log.tsv` + lock + stamp tras spawn (C1, C3) | Implementado; tests en `tests/dream.test.sh` |
| Ejecución de `run` con un worker pi | Probada en uso; los tests usan un `pi` falso (`PI_CMD`) |

## Por qué fuera de banda

| | En banda | Fuera de banda (dreaming) |
|---|---|---|
| Quién | El agente, durante la tarea | Un worker aparte |
| Coste | Compite por contexto con la tarea | Presupuesto propio |
| Visión | Solo la sesión actual | Muchas sesiones a la vez |
| Qué detecta | Lo que el agente decide anotar | Patrones repetidos, herramientas que fallan siempre |

## Flujo actual

El dream lo lanza solo el timer del proyecto (ver [Diseño actual de `run`](#diseño-actual-de-run)). El orquestador no lo lanza: solo presenta las decisiones pendientes.

```mermaid
flowchart TD
    T[timer del proyecto] --> R[cloz-dream run]
    R --> DEC[(buzón de decisiones)]
    S[cloz-start] -->|due: ¿12 h sin dream/last?| AV[aviso DREAM DUE: instalar el timer]
    O[orquestador] -->|presenta pendientes| DEC
    DEC -->|humano responde apply| G[cloz-dream apply]
    DEC -->|humano rechaza| X[descartado]
```

Entradas de `collect` (determinista, sin IA):

- Errores de herramienta (`isError`) en `~/.pi/agent/sessions/--<repo>--/*.jsonl`, agrupados por herramienta y primera línea.
- Reportes del inbox con `STATUS: FAIL` o `BLOCKED`.

El worker solo actúa sobre patrones con ≥2 repeticiones o ≥2 sesiones, abre la evidencia y escribe el diff mínimo. No aplica nada.

### Por qué el orquestador ya no lo lanza

Los dreams caían en sesiones sin relación. Sin timer instalado, un repo no tiene dream automático.

## Diseño actual de `run`

```mermaid
flowchart TD
    T[systemd user timer, cada 6 h; due a las 12 h] --> R[dream.sh run]
    R --> L{lock y due}
    L -->|ocupado o reciente| FIN[salir]
    L -->|libre| C[collect: solo sesiones no vistas]
    C --> DG[digest.md]
    DG -->|sin sesiones nuevas o mismo digest| U[log.tsv: unchanged]
    DG --> H[worker headless pi -p + skill cloz-dream]
    M[(memoria: INDEX.md + *.md)] --> H
    H --> P[proposal.patch]
    P --> V{git apply --check}
    V -->|falla| LOG[log.tsv: rejected]
    V -->|ok| A[approve: buzón de decisiones]
    A -->|responder apply| G[cloz-dream apply]
    A -->|rechazar| X[descartado]
    G --> M
    R --> ST[touch last, solo si el worker terminó]
    A --> LOG2[log.tsv: pending]
```

### A1. Autonomía

`dream.sh run` encadena `collect`, worker headless, `approve` y registro. Se lanza con `pi -p` en vez de `spawn.sh`, porque `spawn.sh` exige estar dentro de herdr (`HERDR_ENV=1`) y un timer no lo está. El timer es un `systemd --user` con `WorkingDirectory=<repo>`: uno por proyecto.

### B1. Señal de correcciones humanas

`collect` añade a `digest.md` una sección con las correcciones del usuario: mensajes de usuario que siguen a un turno del agente y se parecen a "no", "en vez de", "te dije", "otra vez". Es heurística: cada línea cita el fichero de sesión para que el worker confirme.

### B2. Memoria con índice

```text
agent-memory/      en el directorio de estado del repo; cloz-dream memory imprime la ruta
  INDEX.md        una línea por entrada: título, ruta, cuándo leerla
  <tema>.md       hechos y preferencias, con la sesión de origen
```

- La memoria vive fuera del repo (el repo es público), una por repo y la misma desde cualquier worktree. `cloz-export` / `cloz-import` la conservan. Sin git no hay rollback automático: quedan los parches en `dream/patches/`.
- El agente la busca con `grep`; `AGENTS.md` lleva una línea que apunta a `INDEX.md`.
- El dream propone altas, ediciones y bajas dentro del mismo `proposal.patch`. En el parche, la memoria son rutas `agent-memory/<fichero>`; `cloz-dream apply` comprueba repo y memoria antes de escribir en ninguno. Un parche antiguo que toque `memory/` se rechaza entero.
- Las reglas estáticas siguen en `AGENTS.md`, skills y rules. La memoria es para lo que no es una regla: contexto del proyecto, preferencias, decisiones pasadas.

### C1 y C3. Guardarraíles

| Riesgo del video | Medida |
|---|---|
| Procedencia y rollback | `dream/log.tsv` (fecha, estado, detalle); los parches quedan en `dream/patches/`. El rollback en el repo es `git revert` |
| Concurrencia | `flock` sobre `dream/lock`; `approve` revalida con `git apply --check` |
| Obsolescencia | La skill ya pide podar líneas que la evidencia muestra obsoletas |
| Permisos | El worker usa las herramientas del perfil `explore` (incluyen `write` y `bash`); que no edite el repo lo piden la skill y el brief, no está impuesto en código |
| `AGENTS.md` crece | `approve` rechaza un parche que lo haga pasar de 40 líneas (`AGENTS_MAX`) |
| Stamp prematuro | `touch last` pasa a después de que el worker termine |

## Diseño de la memoria (acordado, sin implementar)

Decisiones tomadas con el humano (grilling, 2026-12-19):

| Tema | Decisión |
|---|---|
| Alcance | una memoria por repo y `~/.agents/memory/` global (preferencias del usuario). El dream global corre con otro timer y `DREAM_SCOPE=global`, lee el digest de todos los repos y solo promueve patrones vistos en ≥2 repos |
| Carga | Solo la línea de `AGENTS.md`; el agente abre `INDEX.md` bajo demanda. Sin hook: coste de contexto fijo ≈ una línea |
| Aprobación | El humano aprueba cada parche por el buzón de decisiones (sin autoaplicar) |
| Poda | Cada dream propone borrar entradas con `expires` vencido o contradichas por evidencia nueva |
| Inyección | `approve` lintea el parche: rechaza rutas fuera de `agent-memory/`, `AGENTS.md`, `skills/`, `rules/` y patrones de instrucción sospechosos (`ignore previous`, `curl`, `ssh`, `base64`). El preview cita la evidencia |
| Hash | `run` guarda el sha de cada fichero que el parche toca; `approve` y el apply lo comparan y, si cambió, se regenera. Complementa `git apply --check` |
| Medición | `collect` guarda en `log.tsv` el recuento por patrón; tras aplicar una regla se compara si el mismo patrón reaparece |

Entrada `agent-memory/<tema>.md`:

```markdown
---
title: ...
kind: fact | pref | rule
scope: repo | global
source_sessions: [<fichero>.jsonl, ...]
created: 2026-12-19
last_seen: 2026-12-19
expires: 2027-03-19
count: 3
---
Texto corto. Una idea por fichero.
```

`INDEX.md`: `- [título](fichero.md): cuándo leerla`, una línea por entrada, ordenada por tema. `approve` comprueba que cada fichero tiene su línea y viceversa.

Qué existe ya (verificado): memoria fuera del repo, línea en `AGENTS.md`, `skills/cloz-dream/SKILL.md` admite `agent-memory/<tema>.md`, `flock` y `log.tsv` en `scripts/dream.sh`. Falta: frontmatter y su validación, lint en `approve`, hash base, poda por `expires`, scope global, medición.

## Instalar el timer

Un timer por proyecto; la instancia es la ruta del repo escapada. La unit fija `PATH` con `~/.local/bin` (ahí vive `pi`); tras cambiarla, repetir `cp` y `daemon-reload`.

```bash
mkdir -p ~/.config/systemd/user && cp deploy/cloz-dream@.* ~/.config/systemd/user/
i=$(systemd-escape -p "$PWD")
systemctl --user daemon-reload && systemctl --user enable --now "cloz-dream@$i.timer"
```

Prueba manual sin esperar: `DREAM_FORCE=1 cloz-dream run`, luego `cat $CLOZ_DIR/dream/log.tsv`. El `log.tsv` tiene `fecha  estado  detalle`; estados: `busy`, `unchanged`, `failed`, `pending`, `rejected`, `nothing-repeats`.

## Operación

```bash
cloz-dream due                 # exit 0 si toca
cloz-dream collect [días]      # solo el digest
cloz-dream spawn [días]        # worker en un pane de herdr (interactivo)
cloz-dream run [días]          # headless: lo que ejecuta el timer
cloz-dream approve <patch>     # manda el parche al buzón de decisiones
cloz-dream apply <patch>       # lo lanza solo cloz-decide al responder apply; a mano, solo para repetirlo
cloz-dream memory              # ruta de la memoria
```

Los ficheros viven fuera del repo, en `$CLOZ_DIR/dream/` (`~/.local/state/cloz/<repo>-<hash>/dream/`): `digest.md`, `brief.md`, `proposal.patch`, `patches/`, `last`, `last.hash`, `batch.txt`, `seen.txt`, `lock`, `log.tsv`, `run.out`.

## Límites conocidos

- `collect` solo entiende el formato jsonl de pi.
- Las correcciones humanas se detectan por palabras clave, no por semántica.
- Un parche aprobado a mano puede quedar obsoleto si el repo cambia antes de aplicarlo.
- No hay medición todavía de si los dreams reducen errores repetidos (diseñada arriba, sin implementar).
