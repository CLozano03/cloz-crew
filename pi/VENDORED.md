# Code copied from gentle-pi

Some of `pi/` is copied from gentle-pi (MIT, see `LICENSE-gentle-pi`; published from
[Gentleman-Programming/gentle-shell](https://github.com/Gentleman-Programming/gentle-shell)), taken from **gentle-pi 5.1.0**. Everything under `lib/vendor/gentle-pi/` is copied; the rest of `pi/` is ours.

## Files

| File (under `pi/`) | Status vs 5.1.0 | What we changed and why |
|---|---|---|
| `lib/vendor/gentle-pi/native-fullscreen-interaction.ts` | identical | |
| `lib/vendor/gentle-pi/native-pointer-region.ts` | identical | |
| `lib/vendor/gentle-pi/shell-hover.ts` | identical | |
| `lib/vendor/gentle-pi/rpc-host.ts` | identical | |
| `lib/vendor/gentle-pi/destructive-command-guard.ts` | adapted | `tokenize` exported, for `lib/confirm-delete.ts`; `onGit` callback (the guard refuses `git stash` in workers); `+refspec` push and `checkout .` count as destructive |
| `lib/vendor/gentle-pi/sensitive-paths.ts` | identical | |

Adapted but **not** copied verbatim (no same-name file upstream, so they count as ours): `lib/usage-panel.ts` / `lib/header-row.ts`
(visual language and gauge tones from gentle-pi's `shell-usage-view` and `shell-gauge`, without branding), and `lib/changes.ts` /
`lib/changes-panel.ts` (model and two-pane view from gentle-shell's `shell-changes`, rewritten).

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
3. When pi itself is updated, re-audit what depends on its internals, then extend the list:
   - `AUDITED_PI_TUI_VERSIONS` in `lib/pinned-header.ts` (topbar pin; touches pi-tui's private `layoutRoot`).
   Unaudited versions fall back to plain behavior (scrolling header) instead of failing.
4. Run `npm test` in `pi/`, then open `clozpi` and check the topbar stays on row 0 after filling the screen.
5. Update the table above and the version at the top of this file.

## `voice/`: copied from pi-voice

`voice/` is [earendil-works/pi-voice](https://github.com/earendil-works/pi-voice) **0.2.0** (MIT, see `voice/LICENSE`), taken from the npm package. It is ours to maintain; dependencies are pinned in `voice/package-lock.json`. Changes:

| File | Change |
|---|---|
| `voice/src/transcription.ts`, `voice/src/visualizer.ts` | live text while recording (last 3 rows) |
| `voice/src/keybindings.ts` | Enter and Escape also stop recording and keep the text; no key discards a recording |
| `voice/src/runtime.ts` | no "to discard" hint |
| `voice/src/shortcut-core.ts` | default shortcut `f2` |
| `voice/src/hold-space.ts`, `voice/src/index.ts` | holding Space starts dictation |
| `voice/package.json` | stripped to name, license and pinned dependencies |
