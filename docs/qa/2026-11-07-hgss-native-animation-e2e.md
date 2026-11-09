# HGSS native animation E2E — 2026-11-07

Status: partial implementation verified; original frame parity incomplete. Follow-up findings below supersede the initial Solar Beam projection suspicion.

## Environment and state isolation

Release app, separate bundle `com.pokeailday.macos.uxfixqa`; fixture saves under that bundle only. Canonical real profile untouched. GUI verification used Orca Computer Use because CUA native-pipe startup failed. Background AX actions and returned screenshots were inspected; not all short effects were captured mid-frame.

## Verification

- `make macos-test`: all seven schemes passed; log `/tmp/hgss-final-macos-test.log`.
- After the final background-shake duration fix: PetPresentation157 tests passed; `/tmp/hgss-shake-regression.log`.
- 467 scripts ×2 actor contexts produce terminating receipts, valid texture indices and finite coordinates.648/934 have no diagnostic; this is not a visual accuracy score.
- Source texture snapshots render visible pixels for Vine Whip, Tackle, Flamethrower, Water Gun, Thunder Shock and Screech on both actor sides.

## Actual GUI canaries

| Case | Observed result | Limit |
| --- | --- | --- |
| Charizard42 vs Venusaur100 | Faster opponent Growl precedes player action; Enter advances pages and returns to commands | Controlled opponent only uses Growl |
| Flamethrower | Fire impact visible; PP15→14 | No reference-video frame match |
| Water Gun / Thunder Shock / Screech | Keyboard selection and use; PP25→24 /30→29 /40→39 | Short effect intermediate screenshots did not reliably capture all particles |
| Four-turn state | Actor123/123; target285→225; each selected move costs1PP | This is not a balance benchmark |
| Vine Whip / Growth | Selected and committed; PP15→14 /40→39; Growth special attack+1 | Mid-effect visual parity not established |
| Solar Beam charge/release | PP10→9 on charge, stays9 on release; charge flags clear; target285→278 | Actual capture exposed HUD overlap; source audit later confirmed vertical beams/large flashes are intentional |

## Fixes during verification

- Battle panels no longer dismiss on outside mouse-down; explicit close/Esc remains. Background AX navigation confirms panel continuity, but physical external-click regression remains unverified.
- Background shake68 now contributes its repeated lifetime to script waits; previously the visual existed but was diagnosed/treated as zero-duration.
- Correct Korean subject particle in the battle action prompt.
- Resource-only sprite opcodes73–77 no longer report a missing visual when their resource data is already loaded.

## Remaining implementation and comparison work

Native task and2D sprite choreography, background scanline/raster operations, sprite draw priorities/copies, sound synchronization and comprehensive video comparisons remain. Source capacity-limit diagnostics are distinct from unsupported behavior. Most frequent currently unimplemented operations:

- `Unimplemented visual opcode 82`: 38 actor-context receipts
- `Unimplemented visual opcode 83`: 38 actor-context receipts
- `Unimplemented visual task 75`: 10 actor-context receipts
- `Unimplemented visual task 27`: 10 actor-context receipts
- `Unimplemented visual task 8`: 8 actor-context receipts
- `Unimplemented visual task 76`: 8 actor-context receipts
- `Unimplemented visual task 83`: 8 actor-context receipts
- `Unimplemented visual opcode 31`: 8 actor-context receipts
- `Unimplemented visual opcode 32`: 8 actor-context receipts
- `Unimplemented visual task 25`: 8 actor-context receipts
- `Unimplemented visual task 63`: 6 actor-context receipts
- `Unimplemented visual task 50`: 6 actor-context receipts

The initial screenshot established HUD overlap, but did not establish a trajectory defect. Subsequent source audit confirmed SPA107 vertical axes and large flare scales. Follow-up fixes HUD priority, palette timing, texture sampling and source arithmetic; full per-move frame acceptance remains open.

## Artifacts

`build/ux-review/hgss-native-e2e/README.md` indexes actual captures, fixture snapshots and automated offscreen renders. Relevant captures: `flamethrower-impact.png`, `water-keyboard-selection.png`, `solar-beam-placement-gap.png`. Earlier interrupted01/02 captures are excluded.

Latest Release build passed (`/tmp/hgss-native-final-release.log`), installed to `~/Applications/PokeAIlday.app`. The rebuilt isolated QA app is left open on its move-selection screen; `24-latest-build-ready.png` confirms this final startup smoke and corrected Korean prompt.

## Follow-up: source audit and fixes

- Original HP OAM priority0 is above3D BG0 priority1 (`battle_hp_bar.c290`, `battle_command.c6272`). The app now preserves this layering; source sprites with front/behind-actor choreography are separated, and ordinary move sprites remain belowHUD.
- Native34 uses delay=args1/repeats=args2; delay0 is valid. Hold decrements once rather than resetting per repeat. Regression tests cover this and HUD pixel preservation.
- Source fixed-point rounding/XYZ rotation constants, texture clamp/repeat/mirrored-repeat, negative UV, near/far clipping with perspective-correct UV, newest-first manager draw order and RGB555 vertex-color multiplication are implemented.
- Added sprite5/6/7/8/15/24/26 tracks. Foresight's palette/main-queue synchronization retains a diagnostic; its final offset follows the source(+40DSpx), not an invented return-to-centre.
- Separate Pokémon clone graph58/59/60/61/81/82 and basic75 is connected. It is not the opcode79 asset-sprite table. Source NARC8 CELL77 is a single80×80 cell assembled from sixOAMs; NANR78 repeats cell0 every4frames. Palette snapshots and specialized clone/weather/window subtypes still require validation.
- Background34 three-way selection and brightness85's actual plane selection/timing are connected. Background86 packed-blend configuration is decoded and tested but its full compositor remains pending.
- Both variant0 and1 are covered for all467 moves and both actors (1,868 receipts). These are structural checks, not a frame-equivalence score.
- Actual new QA Release Solar Beam charge/release: PP9 remains9; opponentHP285→278; HUD stays legible through the bright flash. Captures: `build/ux-review/hgss-native-followup/solar-hud-fixed.png` and `03-release-*`. Evolution size comparison: `evolution-size-comparison.png`.

Remaining: native/sprite tasks still diagnosed, background raster/window masks, specialized clone movement, sound synchronization, DS per-fragment depth/polygonID suppression, comprehensive original-video frame comparisons. No claim of full original parity.

Final follow-up: PetPresentation188 tests/37suites passed (`/tmp/hgss-followup-verified-tests.log`); Release build passed (`/tmp/hgss-followup-verified-release.log`), signature verified and real app relaunched from `~/Applications/PokeAIlday.app`. Final startup capture: `build/ux-review/hgss-native-followup/05-final-real-app.png`. Current real save retained.

## 2026-11-09 follow-up

[Current follow-up evidence](2026-11-09-battle-follow-ups.md) supersedes the old native blockers/coverage gaps and historical missing-task lists where explicitly stated. Original-frame parity remains unclaimed.
