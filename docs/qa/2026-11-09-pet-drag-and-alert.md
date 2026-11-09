# Desktop pet drag, original alert and menu QA

## Result

The desktop surface now has an exclusive DragGesture-or-TapGesture instead of a native Button combined with a simultaneous drag. Drag keeps the existing5-point threshold and global-pointer delta tracking. Explicit accessibility button traits/action remain. Only a tap or accessibility press toggles the panel; releasing a drag does not.

The custom frame/system-font `!` and separate unoutlined white triangle were replaced by the original HGSS `sisen_ef` texture, including the original tail/border. Its16×16 raster is displayed at32×32 without filtering, inside the existing6-point inset. The original raster has a transparent1-pixel margin on every edge; no tail is drawn outside the view. Pet canvas/window dimensions and evolution sizing are unchanged.

The main-menu header no longer contains `화면으로`. Ordinary screens retain `메뉴`, footer return and Esc/close remain available.

## Source evidence

Pinned pret revision `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`:

- [movement75](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/asm/unk_02062108.s): `MapObjectMovementCmd075_Step0` invokes the emote function with index0.
- [emote resource loader](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/asm/overlay_01_022001E4.s): model118, animation140 and texture17.
- [field effect archive](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/files/a/1/0/3): NARC103, member17, texture `sisen_ef`16×16.

Reproducible exporter: `scripts/export-hgss-field-exclamation.py` (isolated ndspy4.2.0/Pillow tools environment, not an app dependency). Asset manifest records archive/member/output SHA256. No sound, model or animation archive was bundled.

## Automated checks

`/tmp/pet-drag-alert-final-tests.log`:5 tests /3suites passed: existing drag delta/reset, all151sprite fitting/evolution sizing and actual bundled emote alpha/bounds/light-dark rendering. `/tmp/pet-drag-alert-final-build.log`: Release build succeeded. `git diff --check` and changed documentation links passed. Full macOS/domain/renderer suites were not rerun for this presentation-only change.

Ignored screenshot folder: `build/ux-review/pet-drag-alert/`.

- `original-alert-white.png`, `original-alert-dark.png`: actual component rendered on light/dark; complete border/tail and transparent margins checked.
- `native-exclusive-drag-closed.png`: native pet moved from(110,976) to(164,940), remaining144×144, with only the desktop button and no open game panel. Whole sprite/alert visible.
- `native-click-after-drag.png`: actual short click after drag opens the separate game panel.
- `native-menu-no-redundant-action.png`: main menu has no header return button; six destinations/footer remain.
- `native-drag-keeps-menu-open.png`: drag while menu is open moves the anchored panel and does not close it.

## Native method and scope

Separate `com.pokeailday.macos.dragalertqa` app/profile, deterministic pending-encounter fixture. Real save was never replaced and no real-profile battle/item action was performed. Orca's foreground drag refused the intentionally nonactivating pet window with `window_not_focused`. CGEvent posting permission was already granted; a short native mouse-event harness reproduced actual drag/click input, restoring the original pointer afterward. Orca then observed window coordinates and full app state.

Always inspect the full app after activation: a snapshot explicitly scoped to the144×144 pet window omits the separate game panel. An early scoped observation was incorrectly interpreted as blocked clicking; full-app observations subsequently confirmed both physical and accessibility clicks. Final exclusive-gesture version verified actual click -> close -> drag/drop stays closed -> next physical click opens -> menu -> Esc closes -> AXPress opens -> drag keeps it open.

## Installed deliverable

Installed `/Users/yunbeom/Applications/PokeAIlday.app`; deep/strict signature verification and build-product hash comparison passed. No commit/push requested for this slice.

- `Contents/MacOS/PokeAIlday: a214cf5d47fcc8e2ef4f95ca8ce82e3e89caa7628eabf8e01fd1e4698464729a`
- `Contents/Resources/hgss-field-exclamation.png: 8ba650b3c5e4bde686f3f072e1e120538139da27972e1b808dc7c1d5a6af03f8`
