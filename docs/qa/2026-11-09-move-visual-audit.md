# Remaining move-visual audit — 2026-11-09

Scope: continuation of the user's item3, under the [approved original-move spec](../specs/2026-11-07-hgss-original-move-animations.md) and [runtime plan](../plans/2026-11-07-hgss-motion-runtime.md). Prior blackout/switch edits and concurrently added Pokemon-entry work were preserved. No commit, push or canonical app installation.

## Confirmed integration gaps and fixes

### Role Play: copied artwork and copied height used different identities

`HGSSBattleScene.clonePictureImage` resolves displayed battle species, but `cloneContext` looked up the target's original species/gender. A transformed Bulbasaur displayed Venusaur artwork at the wrong copied height. Both acting sides failed the new regression before correction. Resolve height from `battleAppearanceName` and `battleAppearanceGender`, matching the copied picture. Original identity and battle/save rules are unchanged.

Source NARC5 offsets in the existing metadata distinguish Bulbasaur/Venusaur: back18/13 and front22/6. Their difference moves the Role Play copy by10/32 app pixels. Female Rhyhorn back offset17 versus male14 separately verifies the temporary-gender path.

### Double Team / Minimize: ghosts used original species artwork

The ghost path loaded `actor.name` while the main picture used `actor.battleAppearanceName`. A transformed Bulbasaur therefore produced Bulbasaur ghosts around Venusaur. New tests failed on all14 copied-image assertions across both moves and actor sides. The ghost path now resolves the displayed appearance too. Palette tones, affine geometry and blend coefficients retain their existing source behavior.

Tests exercise real move104/107 scripts and compare the image commands passed to the compositor with source Venusaur art, including each ghost's source palette tone. Selected rendered frames are written to `/tmp/hgss-visual-audit/`; local evidence is copied under ignored `build/ux-review/move-visual-audit/`. These are app renders, not original gameplay captures.

## Pinned source review

Commit `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`:

- [overlay_07.s](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/asm/overlay_07.s): clone creation `ov07_0221D874` transfers picture pixels and reloads the NARC palette with `PaletteData_LoadNarc`; it does not copy the currently faded Pokepic palette. Role Play `ov07_0222B640` obtains target species/gender/form for `GetMonPicHeightBySpeciesGenderForm`. Foresight `ov07_0222DEEC` runs six movement segments, independent OBJ blending and two Pokepic fades.
- [pokepic.c](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/src/pokepic.c): the palette update renders `fadeCur` before incrementing it or clearing `fadeActive`. The owner observes completion on its next callback; fade endpoints and the next fade's start can repeat.
- Source SHA256: overlay `b2c4e883a5e946c65a66d9b16d10384a5eafaec411d9aa91c26770d221d7d5ed`; pokepic `5a3f4141f482acc579cce391aaca0f7e82a3800813a8070d6ff61933b706e201`.

Foresight's existing boundary tests agree with this source ordering: first movement at age5, first endpoint12, final movement endpoint82; white coefficients0 at83,10 at93/94 and0 at104; OBJ hidden at100; owner duration107. No additional ordering change was justified by this review. Background alpha/palette transition tests retain independent coefficients, source phase waits, hardware layer identity, scroll and stop behavior. These are source-state checks, not observed console frames.

## Verification

- Role Play regression failed on both sides before its fix (`/tmp/hgss-visual-roleplay-red.log`). Its fix plus Foresight/background/Tail Glow checks passed14 tests (`/tmp/hgss-visual-source-green.log`).
- Ghost regression failed14 image assertions before the ghost fix (`/tmp/hgss-visual-ghost-red.log`).
- Initial `make macos-test` passed its first four schemes, then compilation could not find concurrently added `HGSSPokemonEntry`. Re-running Tuist generation included the new source; do not represent the interrupted command as a pass. `/tmp/hgss-visual-final-macos.log`, `/tmp/hgss-visual-regenerate.log`.
- Final Debug app build passed after regeneration (`/tmp/hgss-visual-final-build.log`).
- After regeneration, the full presentation suite passed417 tests, including467 moves rendered for both actors and1,868 playback contexts (`/tmp/hgss-visual-final-presentation.log`). AppUpdates8 and GameNotifications5 also passed in resumed checks (`/tmp/hgss-visual-updates.log`, `/tmp/hgss-visual-notifications.log`). The interrupted root command remains recorded as interrupted.
- Final selected-frame refresh and visual inspection are recorded below.

## Original-frame comparison remains open

No emulator, ROM or original capture set was found in the repository/current app environment. External lookup found incomplete gameplay material and fan recreations, not a validated467-move reference set. Archive GIF requests returned HTTP403; they were not treated as acquired frames. No reference pixels were substituted with app-generated images. The upstream build guide also requires a separate ROM toolchain/emulator setup; none was installed by this change.

The new cases close specific implementation gaps; they do not establish every move's original frame equivalence. Remaining acceptance still requires attributable original captures with actor species/gender/form, acting side, move/charge variant, battle outcome and frame timing. Clone palette snapshots, background transition phases and Foresight queue ordering remain explicitly unvalidated against original gameplay frames. Audio remains deferred by the existing user decision.

## Final selected-frame verification

The last refresh initially exposed an existing Transform test comparing idle artwork with the old PokeAPI static image. The concurrently approved [entry spec](../archive/specs/2026-11-09-hgss-pokemon-entry-playback.md) now uses the original NARC base pose for idle. The test expectation was updated to that stable Venusaur pose (with the displayed gender), preserving the independent pre/post-Transform clone assertions and original-identity assertion. No entry implementation was changed by this adjustment.

Final `HGSSClonePictureSnapshotTests`:5 tests passed (`/tmp/hgss-visual-final-snapshots.log`). The refreshed six PNGs cover move104/107/272 on both sides in `build/ux-review/move-visual-audit/after/`. Inspected Double Team player, Minimize opponent and Role Play both-side renders. Double Team ghosts visibly retain Venusaur instead of reverting to Bulbasaur. Minimize retains its multiple shrinking copies. Role Play uses the target appearance at the actor-side copy location. These images are local app evidence, not original-game reference frames. Earlier `before/` images were captured at different selected ticks and must not be used as a same-frame pixel-diff pair.

Repository layout, changed-document relative links and `git diff --check` passed. Full original-game frame comparison remains open as stated above.

## Later reference acquisition

The earlier missing-environment statement above describes the initial audit. The [subsequent isolated reference execution](2026-11-09-original-frame-reference.md) built a hash-matching canonical ROM and captured7,200 original-renderer battle frames through a separately identified setup fixture. Selected comparison exposed and corrected intermediate palette interpolation; full467-move parity remains open.
