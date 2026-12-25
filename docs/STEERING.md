# Steering a running worker

How to talk to a worker while it runs, without breaking what it is doing.

## Concepts

`cloz-send` drops a short message in the worker's **mailbox**. A small extension inside the worker (`worker-mailbox.ts`, active only with `CLOZ_WORKER=1`) polls it every ~1.5 s and delivers it.

| Mode | Flag | Effect on the worker |
|---|---|---|
| steer | (default) | Delivered right after the tool that is running now finishes; the turn continues with your message in context. Not destructive. |
| after | `--after` | Delivered as a follow-up once the worker finishes its whole turn. Use for "also do X when done". |
| now | `--now` | **Aborts** the running tool/turn, then delivers the message prefixed `[interrupted by orchestrator]`. Destructive: a half-run bash/edit/test is lost. Use only to stop a wrong or runaway path. |

## Usage

```
cloz-send w1 "use the repo's existing logger, see /path/to/note.md"   # steer
cloz-send --after w1 "then update the README"
cloz-send --now w1 "stop: wrong branch, read /path/hint.md"
```
Prints `queued <epoch-ms>-<mode>.md` when it went through the mailbox.

In clozpi the orchestrator model has a native tool `cloz_send(id, text, mode)` (steer-command.ts): tell it "dile a w1 que use el logger" and it calls the tool, no skill or bash.


Also in clozpi: `/steer <id> [--now|--after] <text>`. Worker ids autocomplete from the live panes.

## What you see (TUI)

`/steer` prints local-only lines (not sent to the model, zero tokens):
- `→ w1: "<text>" (queued)`
- `✓ w1 received in 2s` once the worker took it
- `⚠ w1 did not ack (worker busy in a long tool or dead)` after 30 s without ack. Normal for a steer during a long tool; `--now` interrupts it. Check `herdr agent read w1 --lines 30`.

In the worker the message appears as a user message `[from <sender>] …`.

## Fallback

Mailbox is used only if `$CLOZ_DIR/steer/<agent>/.alive` is fresher than 15 s (`CLOZ_ALIVE_TTL`). Otherwise (non-pi agents, the orchestrator) `cloz-send` uses `herdr agent prompt`. `--now/--after` are unsupported there: a warning is printed and the message goes plain. Worker→orchestrator messages use this path. A worker whose report was handled has its pane closed: there is nothing left to steer.

## Files (`$CLOZ_DIR/steer/<worker-id>/`)

- `<epoch-ms>-<mode>.md` pending message (written atomically: tmp + mv); processed in name order
- `.alive` touched every 4 s, removed on shutdown
- `done/<name>.md` delivered, `done/<name>.ack` delivery time (epoch ms)

The worker learns its id and dir from `CLOZ_WORKER_ID` / `CLOZ_DIR`, exported by `cloz-spawn`.

## Troubleshooting

- `warning: … no live mailbox`: worker not pi, not started by `cloz-spawn`, or dead; message went via the pane.
- File stays pending in `steer/<id>/`: worker is mid-tool-less hang or extension not loaded (check `ls steer/<id>/.alive`).
- Draft clobbered in a worker pane: that only happens on the fallback path.

## Token cost

Mailbox messages are plain short user messages. Keep them to one line or a path; put long content in a file. `/steer` confirmations/acks never reach the model.

## Notice

The non-blocking push idea comes from [@melihmucuk/pi-crew](https://github.com/melihmucuk/pi-crew) (MIT). No code was copied in this feature.

## Asking about a long command ("how is the benchmark going?")

pi's `bash` blocks the turn, so a message typed meanwhile waits. In the orchestrator, long commands go through `bg_run` (package [pi-background-tasks](https://www.npmjs.com/package/pi-background-tasks), ISC, loaded with `PI_BG_FEATURES=process` by `clozpi`): the job runs detached, the model stays free, you can ask at any time and it reads `bg_status`/`bg_logs`; completion wakes the model on its own. Shipped worker profiles do not have it.
