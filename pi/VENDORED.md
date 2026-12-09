# Code copied from gentle-pi

Some of `pi/` is copied from gentle-pi (MIT, see `LICENSE-gentle-pi`; published from
[Gentleman-Programming/gentle-shell](https://github.com/Gentleman-Programming/gentle-shell)), taken from **gentle-pi 5.1.0**. Everything under `lib/vendor/gentle-pi/` is copied; the rest of `pi/` is ours.

## Files

| File (under `pi/`) | Status vs 5.1.0 | What we changed and why |
|---|---|---|
| `lib/vendor/gentle-pi/vim-normal-engine.ts` | identical | |
| `lib/vendor/gentle-pi/vim-operator-engine.ts` | identical | |
| `lib/vendor/gentle-pi/vim-visual-engine.ts` | identical | |
| `lib/vendor/gentle-pi/vim-editor-adapter.ts` | 2 lines | Added `1.7.0` and `1.8.0` to `AUDITED_PI_EDITOR_VERSIONS` (we run pi 1.8.0) |
| `lib/vendor/gentle-pi/native-fullscreen-interaction.ts` | identical | |
| `lib/vendor/gentle-pi/native-pointer-region.ts` | identical | |
| `lib/vendor/gentle-pi/shell-hover.ts` | identical | |
| `lib/vendor/gentle-pi/rpc-host.ts` | identical | |
| `lib/vendor/gentle-pi/destructive-command-guard.ts` | identical | |
| `lib/vendor/gentle-pi/sensitive-paths.ts` | identical | |
| `lib/vendor/gentle-pi/questionnaire/schema.ts` | identical | |
| `lib/vendor/gentle-pi/questionnaire/validate.ts` | identical | |
| `lib/vendor/gentle-pi/questionnaire/questionnaire-view.ts` | 20 lines | Vim keys: `j`/`k` move, `/` jumps to the free-text row, `Ctrl+D`/`Ctrl+U` page |
| `extensions/ask-user-question.ts` | 17 lines | Import paths re-pointed to `lib/vendor/gentle-pi/`; removed the two gentle-only imports (`auto-permission-answers`, `desktop-feed-answers`) and their calls |

Adapted but **not** copied verbatim (no same-name file upstream, so they count as ours): `lib/vim-prompt-editor.ts`
(trimmed from gentle-pi's prompt editor: kept modal glue, paste framing and visual mode; dropped chrome, image chips and per-user Vim policy)
and `lib/usage-panel.ts` / `lib/header-row.ts` / `lib/prompt-chrome.ts` (visual language and gauge tones from gentle-pi's `shell-usage-view`, `shell-gauge`
and `shell-prompt`, without branding).

## Check against upstream

```bash
pi/scripts/vendor-diff.sh                                   # table: identical / modified N lines
pi/scripts/vendor-diff.sh lib/vendor/gentle-pi/vim-editor-adapter.ts   # full diff of one file
GENTLE_PI_DIR=/path/to/gentle-pi pi/scripts/vendor-diff.sh  # compare against a specific checkout
```

By default it compares with the newest `~/.gentle-shell/versions/*/node_modules/gentle-pi`.

## Updating

Do this when you change the pi runtime version or want newer gentle-pi code.

1. Run `pi/scripts/vendor-diff.sh`. For each `identical` file, copying the new upstream file over it is safe.
2. For each `modified` file, apply the new upstream version, then re-apply the change in the table above.
3. When pi itself is updated, re-audit what depends on its internals, then extend the lists:
   - `AUDITED_PI_EDITOR_VERSIONS` in `lib/vendor/gentle-pi/vim-editor-adapter.ts` (Vim editor).
   - `AUDITED_PI_TUI_VERSIONS` in `lib/pinned-header.ts` (topbar pin; touches pi-tui's private `layoutRoot`).
   Unaudited versions fall back to plain behavior (normal editor, scrolling header) instead of failing.
4. Run `npm test` in `pi/`, then open `clozpi` and check the topbar stays on row 0 after filling the screen.
5. Update the table above and the version at the top of this file.
