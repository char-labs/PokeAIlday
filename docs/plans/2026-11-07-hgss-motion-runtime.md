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
- [ ] Port remaining native visual and 2D sprite tasks, background raster effects and source audio synchronization.
- [x] Correct confirmed Solar Beam HUD priority and zero-delay palette fade defects. Source proves vertical streaks/large flashes intentional; do not invent horizontal trajectory.
- [ ] Compare original game frames for every move, both actors and relevant battle contexts.

## Evidence, 2026-11-07

`make macos-test` passed all seven schemes (`/tmp/hgss-final-macos-test.log`). The subsequent background-shake wait correction passed PetPresentation180 tests (`/tmp/hgss-followup-clone-tests.log`). Source receipts for467 moves ×2 actors terminate and validate finite coordinates/texture indices. A diagnostic-free receipt is not proof of visual equivalence.

Actual QA app battle evidence and remaining gaps: [native animation E2E](../qa/2026-11-07-hgss-native-animation-e2e.md). The app renderer now uses this runtime; earlier notes describing an unconnected independent simulation are superseded.

Spec: [Original moves](../specs/2026-11-07-hgss-original-move-animations.md).

## Audio deferred — 2026-11-08 user decision

Audio playback is outside the current release scope. Do not bundle WAV/SDAT files in the app or DMG. Preserve the exporter and dormant playback code for future work; generated clips live only in ignored `build/hgss-deferred-audio`. The shipping `HGSSMoveTiming.json` retains script wait lengths without audio playback. This decision supersedes earlier audio completion checklist items.
