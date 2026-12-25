# Tokens in clozpi's first call (ticket pi-ligero/01)

pi 1.8.0, claude-sonnet-5-6, run from this repo. Total = input+cacheRead+cacheWrite of the first assistant `message_end`. Two runs per row, same totals.

| config | total | vs today | command (`CLOZPI_HOME=$T`, temp copy) |
|---|---|---|---|
| a) today | 19523 | - | `clozpi -p --mode json "hi"` |
| b) without billion-context | 12369 | -7154 | same; `npm:billion-context` removed from `$T/settings.json` `packages` |
| c) without pi-mcp-adapter | 18013 | -1510 | same; `npm:pi-mcp-adapter` removed instead |
| d) c + built-in MCP | 18468 | -1055 | `clozpi -e builtin:mcp -e builtin:tool-search -p --mode json "hi"` |

**MCP on demand: yes.** With (d), `tool_search` loaded 8 tools and `mcp__context7__resolve_library_id` returned `/reactjs/react.dev` (`isError:false`). Same prompt without the two `-e` flags: the model had no `tool_search` and no context7 tool. The `-e` flags override `"-builtin:mcp"` in settings. Servers come from `~/.pi/agent/mcp.json` (`exposure: "deferred"`; see pi `docs/mcp.md`, "Replace the built-in MCP support").

## Script (deletes the copy on exit; live settings.json and mcp.json checksums unchanged)

```bash
set -uo pipefail
src=$HOME/.pi/agent; T=$(mktemp -d /tmp/clozpi-m.XXXXXX); chmod 700 "$T"; trap 'rm -rf "$T"' EXIT
out=/tmp/measure01-out; mkdir -p $out
cp -a $src/{settings.json,auth.json,models-store.json,trust.json,mcp.json,mcp-cache.json,mcp-npx-cache.json,mcp-onboarding.json,mcp-last-seen-version.json,extensions,npm,git} "$T"/
cp -a $src/keybindings.json "$T"/
sha256sum $src/settings.json $src/mcp.json > $out/live.sha
set_pk() { jq --arg d "$1" '.packages -= [$d]' $src/settings.json > "$T"/settings.json; }
run() { # label prompt extra-args...
  local l=$1 p=$2; shift 2
  env -u CLOZ_WORKER -u CLOZ_WORKER_ID -u CLOZ_DIR -u CLOZ_DENY -u CLOZ_READONLY -u PI_BG_FEATURES -u PI_CODING_AGENT_DIR -u PI_SESSION_FILE -u PI_SESSION_ID -u PI_CODING_AGENT -u PI_PROVIDER -u PI_MODEL -u PI_REASONING_LEVEL -u HERDR_ENV -u HERDR_PANE_ID \
    CLOZPI_HOME="$T" timeout 180 clozpi "$@" -p --mode json "$p" </dev/null >$out/$l.jsonl 2>$out/$l.err
  echo "$l rc=$? $(jq -rc 'select(.type=="message_end" and .message.role=="assistant")|.message|[.usage.input,.usage.cacheRead,.usage.cacheWrite,(.usage.input+.usage.cacheRead+.usage.cacheWrite),.model,.stopReason]' $out/$l.jsonl | head -1)"
}
for i in 1 2; do
  cp $src/settings.json "$T"/settings.json; run a$i hi
  set_pk npm:billion-context; run b$i hi
  set_pk npm:pi-mcp-adapter; run c$i hi
  run d$i hi -e builtin:mcp -e builtin:tool-search
done
P='Use tool_search to find the context7 library docs tool, then call it to resolve the library id for "react". Reply with the tool names you loaded.'
set_pk npm:pi-mcp-adapter; run mcpcall "$P" -e builtin:mcp -e builtin:tool-search
run nocall "$P"
```
