# All-move completion verification

Status: local implementation and silent Release verification complete; full original-video parity remains unverified.

## Scope and source evidence

- 467 original animation scripts, both actor roles and charge/release variants; original pinned pret/pokeheartgold commit `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`.
- 371 local battle catalog rules (151-species level-up catalog plus Struggle). The earlier90 blocked rules are implemented via Teleport and advanced damage31/support27/control31. This does not add all467 moves to the learnset/TM system or a doubles mode.
- Audio is deferred by the user. Historical exporter verification covered266 effects,151 cries and1057 variants; these1474 WAVs are not shipping resources. Silent script waits use15,147 bytes of timing metadata. Exporter limitations remain recorded for future work.
- Korean particles cover151 species and legacy shared messages. Battle XP retains token growth/normalized progress and uses HGSS yields/growth spans with alive-participant shares per defeated opponent.

## Confirmed fixes during follow-through

- Original DS opaque/translucent phases; children use source product-before-shift fixed-point scaling (Razor Wind was invisible because Swift shift precedence differs from C).
- Source Foresight sprite/palette timing, Transform clone snapshot species/pose, committed-state first-mosaic leakage and persistent Substitute display.
- Original move-record bit0x40 controls HUD visibility; the earlier always-visible HUD assumption was wrong. BG2 alpha transition priority1 is composed above platform OBJ3 using the original blend target masks; steady priority3 ties are preserved.
- Wild voluntary switch and participant XP, fainted-alive-bench choice, Pursuit interception, pending Baton Pass and forced replacements, hazards before Healing Wish, temporary forms/PP/ability cleanup, delayed Future Sight cast/arrival and source animation variants.
- Disabled/Taunted/Encored/Imprisoned move eligibility, actual Struggle with PP remaining, substitute HP versus real HP and user-side drain/recoil/self-boosts, source Magic Coat/Mirror Move flags.

## Checkpoints (not final verification)

- `/tmp/hgss-mechanics-domain5.log`:217 Domain tests passed before the last lifecycle/continuation additions.
- `/tmp/hgss-final-all-presentation4.log`: all934 actual scene role receipts passed; overall393-test run had one legacy particle sampling failure after original sound waits stretched the timeline. The test now includes the source live-particle peak instead of assuming20/50/80 percent always intersects particles.
- `/tmp/hgss-all-move-renderer-smoke/manifest.json`:934 role receipts, zero-change rows only119/267, whose source scripts literally end without their own effect (called move playback is separate).
- `/tmp/hgss-all-local-move-rules-smoke.json`: standalone371 actual LocalCombat transactions, selected move announcement/PP ledger/HP invariants passed. SwiftTesting/macOS run still required.

## Reference-video limits

Primary gameplay capture: https://www.youtube.com/watch?v=XHZd4n79Ee0 (HGSS signature/new animations).51 sparse5-second frames were inspected from this262-second reference. This caught the HUD discrepancy and prompted source tracing; it is a subset of moves, not an all467 frame-by-frame comparison. Day/night differences are not automatically defects because this app intentionally uses a fixed day battlefield.

## Final check evidence

Final full macOS run, Release build and isolated native gameplay checks completed below. Real app data was kept separate from the QA profile `com.pokeailday.macos.uxfixqa`.

## Audio scope superseded by user decision

The earlier 1474-WAV export/player verification is historical only. Audio is deferred. WAV assets were moved to ignored `build/hgss-deferred-audio`; no production player is instantiated. Only source timing metadata is shipped so silent animation timing remains stable. Final build/resource verification follows below.

## Silent Release final evidence

- `make macos-test`: all7 schemes succeeded;12+2+236+15+397+8+5 registered tests, with the optional deferred-WAV audit skipped. Logs: `build/ux-review/all-move-completion/macos-test.log`.
- All467 original scripts rendered both roles:934 scene receipts passed. Manifest: `build/ux-review/all-move-completion/renderer-934-manifest.json`. This is not all-original-video parity.
- Clean Release build succeeded: `build/ux-review/all-move-completion/release-build.log`. Actual Release bundle contains0 WAV/SDAT/MP3/M4A/AIFF/OGG files; timing metadata15,147 bytes matches all1474 preserved exported lengths. No production sound player instantiation remains.
- Byte sum of regular files (not DMG compressed size): previous audio-inclusive QA app197,623,020 bytes; new Release50,763,157 bytes; reduction146,859,863 bytes. QA bundle-ID/signature differences are included in the baseline. Size receipt: `audio-deferral-size.json` in the same evidence folder.
- Native QA: wild battle Charizard42 → voluntary Pikachu42 switch; opponent Growl announcement, separate blue attack-down animation/dialogue; Swift → foe faint; separate Charizard/Pikachu experience pages. Each actual participant received1485 raw XP and normalized4200→4227; persisted state assertions passed. Fainted foe stayed hidden on both XP pages. This is a controlled isolated-profile wild battle, not a gym gameplay run.
- Screenshots: `03-silent-release-battle.png`, `04-silent-stat-down.png`, `05-silent-swift-announcement.png`, `06-silent-xp-charizard.png`, `07-silent-xp-pikachu.png` under `build/ux-review/all-move-completion/`. Persisted proof: `two-participant-xp-result.json`.

- Final canonical app installed at `~/Applications/PokeAIlday.app`, ad-hoc signature verification passed, launched with the real profile preserved and party UI visible. Screenshot: `08-installed-silent-app.png`.
- Local verification DMG: `build/pokeAIlday-silent.dmg`,31,029,938 bytes, image verification passed; packaged from the checked audio-free Release app. This is ad-hoc signed and not notarized; it is not a public release.

## Pre-push verification after confirmation repair

`make macos-test` completed all7 schemes:14 app runtime,2 desktop window,236 Domain,15 token tracking,400 Presentation,8 updates,5 notifications (680 registered tests; optional deferred-WAV audit skipped). Actual all467-move/two-role renderer934 receipts passed again. Log: `build/ux-review/party-learning-confirmation/pre-push-full-macos-test.log`. The staged runtime snapshot before the separate party/confirmation fix was materialized without changing the working tree and built successfully; `intermediate-runtime-build.log` records that check. Repository layout, changed-document links and whitespace checks passed. Full original-video frame parity remains outside this evidence.

## CI compiler follow-up

The first remote push run [42391213832](https://github.com/char-labs/pokeAIlday/actions/runs/42391213832) failed to type-check the RGB666→RGB555 optional-coalescing/bit-packing expression in `HGSSMoveBackgroundCompositor`. Split the unchanged channel conversion into explicitly typed red, green, blue and packed intermediates to bound type-inference work. Targeted compositor, palette-cycle and Foresight suites passed13 tests locally (`/tmp/poke-ci-background-typecheck-tests.log`). This is a compiler-portability change, not a new rendering rule; the preceding full7-scheme run remains recorded above.

2026-11-09 correction: the platform-OBJ priority assumption above describes the earlier model. Pinned `BattleSystem_SetBackground` and original captures establish that post-intro platforms are relocated into BG3. The [continued original-frame audit](2026-11-09-original-frame-reference.md) records the corrected exporter/render path and its regression evidence.
