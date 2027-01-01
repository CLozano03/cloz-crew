# clozpi

[← Cloz Crew](../README.md) · [All docs](../docs/README.md)

A personal [pi](https://pi.dev) harness: pi with Vim editing, a fixed topbar, a usage panel, a destructive-command guard and worker profiles.
It is also the runtime the Cloz Crew workers run on (see [../README.md](../README.md)); every pi worker loads the guard below too, and is refused where you would be asked.

## Run it

```bash
~/cloz-crew/install.sh   # links `clozpi`, installs the pinned pi runtime
clozpi
```

| Thing | Where |
|---|---|
| Config, sessions, settings | `~/.pi/agent` (shared with plain `pi`) |
| pi runtime | `~/.cloz-pi/runtime` (pi 1.8.0), independent of gentle-shell's pi |
| Keybindings | `config/keybindings.json` (linked into the config dir); `/hotkeys` shows what is active |
| MCP (off by default) | `clozpi -e builtin:mcp -e builtin:tool-search`; servers in `~/.pi/agent/mcp.json`, tools load via `tool_search`. A worker profile needs `PACKAGES="builtin:mcp builtin:tool-search"` (as `implement`) |
| Skills | Only `config/skills-core.txt`; others via `skill_load`, `/skill-add <name>` or `--with a,b` |
| Print the env a plain `pi` needs to behave as clozpi | `clozpi --print-env` (used by `cloz-spawn`) |

## What it adds

| Feature | Files |
|---|---|
| Vim modal prompt (NORMAL / INSERT / VISUAL, text objects, search, dot repeat) | npm package [`@jadelclemens/pi-vim`](https://www.npmjs.com/package/@jadelclemens/pi-vim), installed by `install.sh` (not in this repo) |
| Topbar pinned to row 0: `~path branch ±N`, model and thinking level, context gauge, cost, usage gauge | `extensions/footer.ts`, `lib/header-row.ts`, `lib/pinned-header.ts` |
| `Alt+U` / `/usage`: subscription windows (5h / 7d) in a panel. Shows the last reading at once; `r` refreshes live (same endpoint and cache as `cloz-budget`), and it refreshes by itself on open if the reading is over 5 min old | `extensions/usage.ts`, `lib/usage-panel.ts`, `lib/usage-state.ts` |
| `Alt+G`: full-screen, read-only changes of every worktree of the repo (uncommitted, untracked and commits over the base), files left and diff right. `j`/`k` file, `Ctrl+J`/`Ctrl+K` scroll, `o` opens in `$VISUAL`/`$EDITOR`, `Esc` closes | `extensions/changes.ts`, `lib/changes.ts`, `lib/changes-panel.ts` |
| Asks before destructive commands (a window with what is deleted, the command and the reason; `No` by default) and writes to sensitive paths | `extensions/guard.ts`, `lib/confirm-delete.ts`, `lib/frame.ts`, `lib/vendor/gentle-pi/destructive-command-guard.ts`, `sensitive-paths.ts` |
| `rm` of temporary or regenerable targets is not confirmed; override with `CLOZ_RM_SAFE` ([rules](../docs/GUIDE.md#9-prompts-and-guards)) | `lib/safe-rm.ts` |
| Structured questions to the user | npm package `@juicesharp/rpiv-ask-user-question` (in `config/settings.default.json`). A question typed into a form gets a reminder to answer it before any new form, and is not an approval (`extensions/guard.ts`, `lib/typed-question.ts`). The form takes about half the terminal (12 rows at least) and its options scroll inside; the working loader is hidden meanwhile, so on 80x20 the last 2 lines above the form stay visible and PageUp reads the rest (`extensions/form-height.ts`) |
| `/accounts`: several logins of the same provider (e.g. several Claude plans), switched without logging in again. Workers and `cloz-budget` use the default account, not the one switched in your session | npm package `@narumitw/pi-accounts` (pinned in `config/settings.default.json`), `scripts/profiles.sh`, `scripts/usage-now.sh` |
| `/context`: what fills the context (base prompt, tools, messages, what each extension injects) | npm package `pi-context-view` (in `config/settings.default.json`) |
| `/corte` (you type it; never automatic, not in workers): lists running background tasks once the turn ends, again after each answer and before switching, asks about any not confirmed yet (also if the list cannot be obtained), has the agent write `relevo.md` (≤40 lines) in the project state dir, then continues in a new child session. `read` is refused on the old transcript | `extensions/corte.ts`, `lib/corte.ts` |
| Palettes as pi themes: `tokyo-night` (new installs, with `terminalTheme: false` so `pi-claude-code-ui` does not force `system`), `catppuccin`, `kanagawa`, `rose-pine`. Existing settings are not rewritten until you pick in `/customize` | `themes/`, `config/settings.default.json` |
| `/customize`, also opened by `/settings`: one panel by category (look, model, workers, voice, agent, pi), settings only. Up/down or `j`/`k` move, `Ctrl+N` / `Ctrl+P` (or `Tab`) jump category, left/right or `h`/`l` change the value, `Esc` closes. Switches apply and are saved at once in `~/.config/cloz/pi.json` (`CLOZ_PI_PREFS`); `CLOZ_MODEL_SWITCH` and `CLOZ_TOOL_MAX_*` beat the file at startup. Everything opens inside the window and `Esc` goes back a level: model, worker profiles, skills, and other extensions' commands (voice, `/cc-tools`), because the panel lends its window to the shared `ctx.ui` while it is open. Only pi's own menus (marked ↗) open outside | `extensions/customize.ts`, `lib/customize.ts`, `lib/prefs.ts`, `lib/filter-list.ts`, `extensions/vim.ts` (the `/settings` rename) |
| Palette row of that panel: left/right preview, `Enter` saves, `Esc` puts the old one back. Saving sets `theme` and `terminalTheme: false` in pi's user settings and changes only `name` in herdr's `[theme]` (`HERDR_CONFIG_PATH`, else `~/.config/herdr/config.toml`), then `herdr server reload-config`. No config or no `name`, or a failed reload (old name put back): pi changes, herdr does not, and a notice says so | `lib/customize.ts`, `lib/json-file.ts` |
| Sent prompts sit on a band in the theme's `searchMatchBg` (the line being typed has none); `system` gets fixed colours, as herdr reports no terminal colours | `extensions/prompt-band.ts`, `lib/band.ts` |
| `cloz-*` messages show as a status band plus one line; `Ctrl+O` shows the full text (the model always gets it all) | `extensions/report-card.ts`, `lib/report-card.ts` |
| `/profiles`: browse and edit worker profiles | `extensions/profiles.ts` (same files as `cloz-profiles`) |

Keys we changed: `Ctrl+P` / `Ctrl+N` browse prompt history, `Alt+U` opens usage, `Alt+G` opens the changes viewer. Everything else is in `config/keybindings.json`.

## Layout

```
pi/
  bin/clozpi            launcher (config dir, runtime, --print-env)
  config/               keybindings.json
  extensions/           what pi loads (package.json -> "pi.extensions")
  lib/                  our code
  voice/                voice dictation, also loaded by pi
  themes/               the four palettes
  lib/vendor/gentle-pi/ code copied from gentle-pi, see VENDORED.md
  tests/                node --test
  scripts/              test.sh, vendor-diff.sh
```

## Tests

```bash
cd pi && npm test      # runs node --test with the packages of the cloz-pi runtime; writes nothing in the repo
```

They cover rendering, the topbar pin against a fake TUI, and extensions (guard, crew-inbox, `/corte`, `/customize`) against a fake pi.
They do **not** run pi: the Vim editor and the real wiring are checked by using `clozpi`.

## Updating pi

The topbar pin depends on pi internals and only activates on audited versions. Other versions fall back to a scrolling header. See [VENDORED.md](VENDORED.md#updating) for the procedure and the two lists to extend.

## Not verified live

A real herdr reload from `/customize` (its look and the `/settings` rename were checked in tmux).
Mouse clicks and wheel with the pinned topbar, resizing the window, switching between fullscreen and regular mode in one session,
and whether the `Alt+U` panel covers the topbar.
