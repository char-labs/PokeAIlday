# Pokemon entry playback verification

Spec: [approved entry playback](../archive/specs/2026-11-09-hgss-pokemon-entry-playback.md).

## Source comparison

- HGSS revision `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`: `src/pokemon.c` NARC_ReadPokepicAnimScript selects front bytes3–42/back46–85 of89-byte records; sub_0207294C selects the motion program and start delay. `src/pokepic.c` resets pose/x offset at script completion.
- `asm/overlay_12_battle_controller_opponent.s` ov12_02261F38 starts both pose and body motion; completion paths check both sub_02017068 and Pokepic_IsAnimActive. `asm/unk_02016EDC.s` implements34 motion opcodes and four concurrent transforms. Battle manager initialization passes flipSprite=0, matching the exported unflipped tracks. The matching readable Platinum interpreter is pinned separately; it runs only in the offline exporter.
- Mewtwo front: pose1 for10 ticks, pose0 for12 more, motion15 with39 samples. The previous common54-tick entrance would finish before a motion beginning at tick24 completed. New entrance waits for front and back tracks. The raised-arm pose in the user's screenshot exists in the original sheet; replacement art was not required.
- Exported all151 front/back programs and554 original gender/side sheets (566 side/gender references after aliases); absent male art for female-only species aliases its existing female sheet. PNG palette index0 is transparent. Source records, archive hashes, original pose instructions and interpreter pin are retained in HGSSPokemonEntry.json.

## Checks

- Regression first: existing sprite tests failed on APNG canvas size and Mewtwo changing poses with ordinary battle ticks. After the fix, targeted24 tests across four suites passed.
- Exporter: seven offline tests pass, including first-draw delay consumption and subsequent duration+1 semantics, finite loop counters, exhausted scripts, safety bounds, start delay/reset and Mewtwo's source record.
- Presentation coverage: all151 front/back tracks and original sheets decode; final and out-of-range samples restore base pose, offsets, scale and rotation; both incoming sides and reduced motion use explicit clocks correctly.
- SwiftUI ImageRenderer produced20 source-driven512×384 scenes for Mewtwo, Bulbasaur, Charizard, Magikarp and Ditto. Mewtwo start/final images visually inspected: raised-arm second pose at entry, original first pose at completion. Files: `build/ux-review/pokemon-entry/`.
- Final targeted run after correcting first-draw timing:24 tests/four suites passed (`/tmp/pokeailday-entry-tests-final.log`). Exporter seven tests also passed with final assets.
- Debug app build passed in isolated `/tmp/pokeailday-entry-app-derived`; built HGSSPokemonEntry.json SHA256 matches the final source manifest. No installation was performed.
- `make layout-check`, entry-doc relative links and `git diff --check` passed.
- Initial `make macos-test`: GameSyncClient21, DesktopPetWindow2, PetDomain271 and TokenUsageTracking15 tests passed. Presentation421 tests found one Transform idle-art representation mismatch; all467-move/both-side rasterization passed in436.680s. The mismatch was corrected by sharing original base-pose loading between idle, move and clone paths; the targeted29 tests/five suites then passed.
- A palette regression exposed the original tooling rule: back PNGs store the shiny palette; normal front/back art both use the front PNG palette (`tools/scripts/make_pokegra.py`). The exporter now applies that rule. All302 normal base poses are pixel-identical to the existing normal static art (transparent RGB normalized). This justifies retaining the completed467-move rasterization evidence without repeating it after the loader/palette correction.
- Final presentation run excluding only the completed all467-move smoke test:420 tests/89 suites passed in77.954s (`/tmp/pokeailday-entry-presentation-final.log`). The prior all467-move test remains passed as above; the initial root Make invocation itself remains recorded as failed, not relabeled as a pass.
- Final AppUpdates8 and GameNotifications5 tests passed; final Debug app build passed (`/tmp/pokeailday-entry-app-build-final.log`). All seven suites in the existing root macOS check path were exercised, with presentation verification split as documented.
- Cancellation review: each async entrance frame checks Task cancellation before mutation; each entrance owns a UUID and only that owner clears its frame on exit. Encounter IDs remain consumed on interruption, so reopening produces canonical static art. This is source-review evidence, not a live hide/reopen race test.

## Limits

No emulator/game-video pixel oracle or live app click-through was used in this change. Original body/pose data and rendered start/end states are verified, while entire HGSS overlay transitions, audio, DS scheduling and rasterization parity are not claimed. Ball arcs/scene slides retain their documented reconstruction boundary. Cancellation uses Task cancellation plus encounter identity and entrance ownership; a live hide/reopen race remains outside the automated screenshot evidence. Existing unrelated worktree changes and real saves are preserved; no install, commit or push is performed.
