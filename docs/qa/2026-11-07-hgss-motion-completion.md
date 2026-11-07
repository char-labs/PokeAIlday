# HGSS motion completion follow-up

Status: implementation and verification in progress. Original frame parity for all467 moves is not established.

## Current change

- Desktop pet canvas120×112 and transparent surface144×144; preserve all151 species and evolution-area sizing.
- Replace per-sprite painter ordering with a shared native particle/Pokepic depth buffer, original independent OBJ alpha coefficients and RGB6 composition.
- Connect BG3 scroll/raster/palette animation with separate foreground/underlay colour targets.
- Read original NARC180 picture records and NARC5 sprite alignment for all151 species. Missing original gender records remain absent.
- Keep animation state out of combat/save mutations. Transform/substitute picture choices apply only to presentation.

## Verification evidence

PetPresentation254 tests passed in `/tmp/hgss-completion-test4.log`, then261 passed in `/tmp/hgss-completion-test5.log`. These runs precede the latest native task and shadow integration. Later verification must replace this provisional evidence before claiming completion.

## Known scope still requiring verification

- Remaining native/managed sprite tasks and context-dependent branches.
- Original sound sequencer/ADPCM/PSG integration (source assets located; app audio engine absent).
- Direct original-game frame comparison for every move and relevant actor/context.
- New Release app GUI tests and saved captures for this follow-up.

## First Release GUI checkpoint

Release build passed (`/tmp/hgss-completion-release.log`) after Presentation270 tests passed (`/tmp/hgss-completion-test8.log`). The separate QA bundle was installed and launched. The pet surface was observed at144×144 with Charizard wings/tail inside its window. Real profile was not replaced with a fixture.

Actual wild battle: Charizard42 vs Venusaur100; opponent Growl preceded player Flamethrower; Enter advanced to the distinct super-effective page and then action selection. PP15→14, targetHP285→232. Original particles were visible and did not cover the HUD. Captures: `build/ux-review/hgss-motion-completion/01-pet-expanded.png`, `02-evolution-sizes.png`, `03-battle-idle.png`, `05-next-action-5.png`, `07-next-dialogue.png`, `08-turn-complete.png`. Files named04-flamethrower-* actually capture the earlier opponent Growl page; the visible Flamethrower is in05-next-action-*.

Later source ports and the top-OBJ/mosaic correction still require a subsequent validation/build checkpoint.

## Broad native checkpoint

The first `make macos-test` attempt passed GameSyncClientTests, DesktopPetWindow, PetDomain and TokenUsageTracking, then stopped at one Presentation fixture using optional CGFloat/Double equality despite identical fixed-point values. The fixture now unwraps the value and compares the source integer representation. No production motion was changed for that assertion.

PetPresentation294 tests then passed (`/tmp/hgss-completion-test10.log`), followed by AppUpdates8 and GameNotifications5 tests (`/tmp/hgss-completion-appupdates-test.log`, `/tmp/hgss-completion-notifications-test.log`). Together these cover all seven macOS schemes. Original Dig crop has a whole-scene integration render at `build/ux-review/hgss-motion-completion/09-dig-crop-render.png`; body pixels change while the HP panel stays unchanged.

Original body centres now use the source single-battle base coordinates64/112 and192/50 DS plus NARC5 alignment, subtracting shadow height only for front pictures. SPL variant anchors remain separate: their source camera/world coordinates are not species body centres.


## Battle feedback checkpoint (Release4)

Domain158 tests passed in `/tmp/hgss-feedback-domain3.log`. Release4 built successfully in `/tmp/hgss-feedback-release4.log`. These results include the Korean grammar, raw battle XP conversion, participation and typed stat-change receipts.

An isolated QA profile executed actual wild turns (Charizard42 versus Venusaur100). Growl produced a separate attack-down page and original blue descending pattern on the player; Screech produced a separate defense-sharply-down page and the same pattern on the opponent. Saved stages were attack−2 and defense−2 after two turns, with Flamethrower PP15→14 and Screech40→39. Flamethrower was visibly in front of the Venusaur picture while HUD pixels stayed clear.

Captures: `16-growl-announcement.png`, `17-growl-stat-1.png`, `18-flamethrower-front-6.png`, `19-flamethrower-effectiveness.png`, `20-screech-announcement.png`, `21-screech-stat-1.png` in `build/ux-review/hgss-motion-completion/`. State evidence: `feedback-after-turns.json`.

A second isolated fixture started the opponent at1HP. The actual strike command produced effectiveness → faint → experience pages. The source reward was2971 raw XP; saved normalized progression became4255 with raw carry2971/span5328. `23-experience-0.png` and `23-experience-3.png` show the rail growing; `experience-after-ko.json` records the committed result. This is a controlled QA fixture, not a normal random encounter or all-move gameplay coverage.

Presentation373-test run reached three canary failures in `/tmp/hgss-feedback-presentation3.log`: two exposed the invisible Transform clone, while the DarkVoid fixture requested a native task outside its original actor branch. These are being resolved before the final checkpoint. Source-frame equivalence for every move and original audio remain unverified.

The new XP HUD also retains actual progress while an evolution decision waits; the older token-only pending-evolution full-rail convention is preserved until a matching battle carry exists. Reduced-motion mode skips XP scrolling. These two final changes require the next test/build checkpoint.


## Transform canary correction

The Transform canary exposed a production defect: clone creation inherited temporary Pokepic visibility (attribute14). Original clone creation checks VANISHED(attribute6), so native40's temporary hide must not hide the clone. The tracks now distinguish these states and regression fixtures cover both temporary hidden and genuinely vanished bodies. DarkVoid's alternate actor branch is tested using its actual SPL path, explicitly verifying the absence of native75 there.


## Final automated checkpoint

`make macos-test` passed all seven schemes in `/tmp/hgss-feedback-all-macos.log`: GameSyncClient12, DesktopPetWindow2, PetDomain158, TokenUsageTracking15, PetPresentation375, AppUpdates8, GameNotifications5 (575 tests total). The renderer canary passed both actors and wrote72 frames plus a manifest copied to `build/ux-review/hgss-motion-completion/native-canaries/`. Transform phase changes and the source-specific DarkVoid branches now pass. No original audio or all-move video equivalence is established by these tests.

Final Release5 passed in `/tmp/hgss-feedback-release5.log`. Installed at `~/Applications/PokeAIlday.app`, signature verification passed and native PID61657 launched. The real profile remains separate from QA fixtures; its party panel was opened and captured in `26-final-release5-panel.png`. The final app is left running with that panel visible.
