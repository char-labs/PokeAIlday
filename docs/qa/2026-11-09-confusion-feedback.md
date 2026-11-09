# HeartGold confusion feedback verification

Date: 2026-11-09. Scope: local battle confusion visuals and explicit transient receipts.

## Original evidence

Pinned pret/pokeheartgold revision `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`:

- `include/constants/battle_subscript.h`: `BATTLE_ANIMATION_CONFUSED = 6`.
- `subscript_0037_Confuse.s`: move animation when applicable, common animation6, then infliction text.
- `subscript_0038_Confused.s` / `subscript_0039_HurtSelfInConfusion.s`: active-confusion text, WaitButtonABTime30, common animation6; self-hit then gets its own text and HP-update subscript.
- `subscript_0040_SnapOutOfConfusion.s`: recovery text, no common animation.
- `BattleController_EmitPlayStatusEffect`: actor and target are the same battler.
- `files/a/0/6/1` member6: SPA27 emitter5, callback17 with `[0,1,5,0,0,0]` and `[1,0,8256,0]`; repeat-sound command25 `[2001,-117,4,4]`.
- `subscript_0002_UpdateHp.s`, `BattleIOCmd_FlickerBattler`, `ov12_0225A9B0` and `ov12_0225FF80`: six visibility toggles at main-queue callbacks0/3/6/9/12/15, visibility restored at16 before HP scrolling. No invented shake.

Archive SHA256 `190a0947c75ac6f1db52bebc21679ed3fb0fbbd10ff87a2f8c4d82bc6147a3e8` was checked against `git show PIN:files/a/0/6/1` in the pinned local source checkout. Member SHA256 `d8739679aa03b3b742850378524e21b99ca3169b2032d03cf4cf893ba8d5a6dc` and exact script words are recorded in the exported JSON. Adapter `targetRange:16` expresses the original same-battler controller context; it is not a modified source command.

## Checks run

From `apps/macos`, after `tuist generate --no-open`:

- `xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetDomain -destination 'platform=macOS' test`: 303 tests/59 suites passed, before adding the final two focused edge-case tests. Log `/tmp/poke-confusion-domain-full.log`.
- Final focused `-only-testing:PetDomainTests/LocalConfusionFeedbackTests`: 4 tests passed, including both-side normal action/self-hit, reapplication/recovery, rampage/flinch and self-hit KO. Log `/tmp/poke-confusion-domain-final2.log`.
- Final presentation selection `HGSSConfusionTests` and `LocalBattleDialoguePresentationTests`: 8 tests passed; covers source commands, both-side placement/context, finite particles, active-message delay, static reduced motion, self-hit blink before HP and restoration at KO. Log `/tmp/poke-confusion-presentation-final.log`.
- Original playback/particle callback regression selection plus confusion: 21 tests passed, including all467 move receipts in both directions. This run preceded the last message-delay/self-hit-timeline refinement; final focused tests above cover that refinement. Log `/tmp/poke-confusion-playback-regression.log`.
- Earlier sound/dialogue/confusion selection: 17 tests passed, including original sound repeat/pan/timing tests. Log `/tmp/poke-confusion-presentation2.log`.
- Pre-berry-integration `xcodebuild -workspace PokeAIlday.xcworkspace -scheme PokeAIlday -destination 'platform=macOS' -configuration Debug build`: BUILD SUCCEEDED. Log `/tmp/poke-confusion-app-final.log`.
- Exporter rerun and pinned-archive hash check passed; `git diff --check` passed.

## Visual evidence

`scripts/hgss-confusion-probe.swift` renders the actual `HGSSBattleScene` with an explicit test-resource bundle and also offers an isolated native frame scrubber. It does not load app saves, start token monitoring, request notifications or access accounts.

- Native preview inspected with both-side original duck particles visible, at script frame12 (before adding the15-main-tick message lead-in; the corresponding final frame is27).
- Final snapshots in ignored `build/hgss-confusion-reference/frames-final/`: both-side confusion snapshots, self-hit hidden/visible states, HP before/after and effect cleanup. Visually inspected player self-hit frames15/50 and opponent active frame30 after the final refinement.
- Original common-script playback is53 main ticks; active-confusion presentation includes15 lead-in ticks for WaitButtonABTime30, total68. Self-hit page is15 lead-in +17 flicker callbacks + existing18-tick HP scrolling. Reduced motion is8 ticks with no flicker.
- The temporary native preview process was stopped and its app bundle unregistered/moved to Trash after inspection. Existing installed app/test processes were not stopped by this task.

## Limits

This verifies source/script/resource reuse, deterministic playback behavior, native rendered frames and app compilation. It does not establish pixel-for-pixel or real-time FPS parity against a running HeartGold ROM, nor a full installed-app battle replay after replacing the user's running app. Existing playback retains the diagnostic `Pokémon clone palette snapshot not frame-validated`; tests assert that known diagnostic rather than hide it.

Original SE2001 commands and timing remain in the script, but audio files/playback are still deferred under the existing product policy. No sound export/install was performed. The Korean text is a semantic translation, not verified Korean-release transcription.

Final item-trigger integration: Pluck/Bug Bite and Fling now attach the same explicit infliction receipt when their existing item effects introduce confusion. `LocalConfusionFeedbackTests` + `LocalAdvancedDamageEffectsTests` passed23 tests; this includes a disliked Figy Berry regression. Log `/tmp/poke-confusion-domain-berry.log`. No item/RNG/damage rule was changed. The final PokeAIlday Debug build also succeeded after this change (`/tmp/poke-confusion-app-berry.log`).

No commit, push or release/install was requested or performed. Other sessions' existing modifications remain intact.
