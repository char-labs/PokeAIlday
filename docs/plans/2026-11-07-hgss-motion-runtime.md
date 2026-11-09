# Original HGSS motion runtime

Scope approved by the user's request for original motion across all moves. Status: in progress. Full original frame parity is not verified.

- [x] Decode all 467 move scripts at validated word boundaries (17,605 commands).
- [x] Connect source-selected emitters, waits, branches and inline callbacks to app playback.
- [x] Replace generic lifetime-to-target movement with source-based fixed-point SPL simulation, shared manager pools, children and six behavior families.
- [x] Connect original camera/projection and textured particle quads; retain source-side variants.
- [x] Export and connect original NCGR/NCLR/NCER/NANR sprites and background tilemaps.
- [x] Port Growth, Meditate, Flash, Splash, Tail Whip, translations, shakes, affine tasks, Double Team and Minimize tracks.
- [x] Keep PP, damage and combat RNG independent of presentation. Distinguish charge/release and blocked actions.
- [x] Run the complete macOS test target and actual isolated-profile battle canaries.
- [x] Connect native/2D task and raster/window paths used by the tested single-battle contexts; recheck1,868 contexts for all unsupported-operation diagnostics. Source audio remains explicitly deferred.
- [x] Correct confirmed Solar Beam HUD priority and zero-delay palette fade defects. Source proves vertical streaks/large flashes intentional; do not invent horizontal trajectory.
- [ ] Compare original game frames for every move, both actors and relevant battle contexts.

## Evidence, 2026-11-07

`make macos-test` passed all seven schemes (`/tmp/hgss-final-macos-test.log`). The subsequent background-shake wait correction passed PetPresentation180 tests (`/tmp/hgss-followup-clone-tests.log`). Source receipts for467 moves ×2 actors terminate and validate finite coordinates/texture indices. A diagnostic-free receipt is not proof of visual equivalence.

Actual QA app battle evidence and remaining gaps: [native animation E2E](../qa/2026-11-07-hgss-native-animation-e2e.md). The app renderer now uses this runtime; earlier notes describing an unconnected independent simulation are superseded.

Spec: [Original moves](../specs/2026-11-07-hgss-original-move-animations.md).

## Audio deferred — 2026-11-08 user decision

Audio playback is outside the current release scope. Do not bundle WAV/SDAT files in the app or DMG. Preserve the exporter and dormant playback code for future work; generated clips live only in ignored `build/hgss-deferred-audio`. The shipping `HGSSMoveTiming.json` retains script wait lengths without audio playback. This decision supersedes earlier audio completion checklist items.

2026-11-09: [current audit](../qa/2026-11-09-battle-follow-ups.md) separates remaining frame-validation gaps from already connected tasks. Original-reference frame comparison remains open.

## 2026-11-09 remaining visual audit

User requested continuation of item3. Preserve existing uncommitted blackout/switch work. Within the approved original-move spec:

- [x] Compare clone source palettes and Foresight palette/callback ordering with the pinned source.
- [x] Check Role Play's copied picture coordinates against the displayed temporary species/gender on both actor sides; correct it and the confirmed Double Team/Minimize copied-art gap.
- [x] Add targeted regression/render evidence, run affected presentation checks and update current knowledge.
- [x] Obtain selected original gameplay frames; full original-video parity remains unverified. Earlier acquisition was blocked; the later isolated build and selected captures are recorded below. Do not use fan recreations as original evidence.

[Additional source/visual audit](../qa/2026-11-09-move-visual-audit.md) records the actual fixes separately from missing original-video acceptance.

## Original reference execution follow-up

User requested the remaining original-frame work on2026-11-09. Use an isolated local reference environment under ignored `build/hgss-frame-reference/`; never ship its ROM, emulator or source checkout with the app.

- [x] Build pinned upstream HGSS in an isolated amd64 container and verify the canonical ROM hash before calling it an unmodified reference.
- [x] Build a pinned headless DS emulator and record its software-renderer configuration.
- [x] Capture attributable original battle/animation frames with explicit scenario and timing metadata; keep setup adaptations separate from unmodified-original evidence.
- [ ] Compare captured cases with app output, fix demonstrated differences and record uncovered cases. Self-rendering alone does not close this acceptance criterion.

[Original reference execution and comparison](../qa/2026-11-09-original-frame-reference.md): canonical hash verified, four moves captured on both sides (7,200 frames); selected comparison exposed the intermediate palette-shift precedence bug. Broad original parity remains open.

Observed Role Play palette cadence and the pinned main-loop VBlank waits also corrected original move playback from60Hz to nominal30Hz. The underlying script frame indices are unchanged.

## Remaining frame comparison, continued

User authorized continuation. Pinned `BattleSystem_SetBackground` copies platform OBJ character pixels into BG3's character data at palette indices0x70…0x7f, then disables both source platform sprites. The app's persistent separate-OBJ platform assumption conflicts with that source and the captured Role Play fade. Correct the exporter/runtime at this boundary rather than tinting only Role Play.

- [x] Reproduce BG3 platform relocation in the original512×256 texture, preserving transparent source texels and the original tilemap/palette.
- [x] Remove persistent platform OBJ overlays from the post-intro battle renderer; exercise fade, scroll and background replacement at the shared BG3 path.
- [x] Align existing original move captures to native animation ticks and compare selected frames on both sides, then expand attributable move coverage with explicit gaps.
- [x] Run targeted checks, relevant broad presentation validation, inspect images, update current knowledge and evidence.

## Actual outcome and phase verification

- [x] Execute original menu-driven miss, type immunity, Double Kick and Bullet Seed probes and inspect outcome flags, animation starts, HP transitions and PP consumption.
- [x] Execute app local combat through `LocalCombat.turn`; compare emitted presentation steps with the observed original sequence.
- [x] Measure selected particle cases with matched SPL seed and separate lag1/lag2 hypotheses.
- [ ] Resolve demonstrated multi-hit receipt/presentation aggregation and remaining graphics-plane/particle differences before claiming parity.

[Evidence and uncovered contexts](../qa/2026-11-09-hgss-combat-outcome-reference.md). This pass changes QA tools and evidence only, not product/domain behavior.
