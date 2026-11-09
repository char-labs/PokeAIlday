# Rampage Fight action QA

## Correction

Both mouse Fight and keyboard main-menu Fight now call one handler. A valid local rampage continuation submits the locked slot immediately, even when its PP is zero. Otherwise Fight opens the normal move grid. Domain command validation shares the same slot/move-identity check, fixing the case where a zero-PP locked move was rejected because another move still had PP.

Existing duration, first-use-only PP cost, interruptions and ending confusion remain unchanged. No action is scheduled automatically without the requested Fight selection.

## Automated evidence

See `/tmp/battle-motion-final-domain.log` (297 tests) and `/tmp/battle-motion-final-presentation.log` (13 tests). Thrash/Outrage domain cases cover continued use, unused alternate move PP, completion confusion and lock removal. Command-level fixtures cover zero PP with another available move. Presentation policy covers Thrash/Outrage/Petal Dance, expired/missing/mismatched slots, fainted actors and forced replacement.

## Native evidence

Final Release succeeded (`/tmp/battle-motion-final-build.log`). Isolated `com.pokeailday.macos.motionqa` profile, valid Snorlax100 fixture with1000HP; both continuing moves at slot1 andPP0, alternate Splash at slot0 with40PP.

- Thrash: clicked Fight on the main command screen. UI moved directly to playback, never the move grid; saved last-used move37, slot1, alternate PP40 and continued movePP0. On completion, the lock disappeared and confusion2 was recorded. After acknowledging all action pages, clicking Fight opened the normal move grid again.
- Outrage: Enter on the main Fight selection moved directly to playback; saved last-used move200, alternate PP40, continued movePP0, lock removed and confusion2. Foe HP decreased exactly once.
- Screenshots: ignored `build/ux-review/rampage/`: `thrash-fight-direct.png`, `thrash-used.png`, `thrash-ended-move-grid.png`, `outrage-enter-direct.png`, `outrage-used.png`.

Real game save was not replaced or used for combat actions. No commit/push requested for this slice.
