# Other forced battle actions QA — 2026-11-09

## Implementation

`LocalBattleMoveAvailability.forcedAction` now returns a typed stored move continuation or recharge. Stored charging slots are one-based and validated against the actual move. Rampage/Rollout/Uproar retain their existing counters and matching lock. Both click/Enter Fight use this shared result. Command validation accepts committed PP0 continuations, while normal PP0 selection remains rejected. Recharge submits no selected move to combat rather than accidentally selecting Struggle.

No damage, duration, PP cost, weather exception, confusion, interruption, save schema, audio or server policy was changed. Existing atomic command saves and XP/exit playback remain intact. Unrelated renderer work in the shared workspace was preserved.

## Automated evidence

- `/tmp/forced-action-domain.log`:301 tests /58suites passed. Fixtures cover all7current two-turn attacks (13,76,91,130,143,291,340), matching one-based slots andPP0, Rollout/Uproar continuation/completion, both recharge moves (63,416), unchanged alternate PP, one opponent action, rejection of ordinary PP0 selection and interruption of charge by sleep. Existing rampage, weather, recoil and combat tests also passed.
- `/tmp/forced-action-runtime.log`:26 tests /12suites passed, including queued-command gating, save/result/prize atomicity and no repeated XP.
- `/tmp/forced-action-presentation.log`:3 tests /1suite passed, including all forced-action categories and expired/mismatched/invalid slots, fainted actors and forced replacement. Tests use real Rollout/Uproar move IDs.
- These330tests are targeted evidence, not a claim that every renderer/native flow ran.

## Native verification

Final Release and isolated native observations are recorded below. QA fixtures are under ignored `build/ux-review/forced-actions/`; the real game save is never replaced or used for combat actions.


Native QA used `com.pokeailday.macos.forcedqa`, Gyarados23 with alternate Splash40PP and a forced move at slot1 with0PP, versus Snorlax100 using Splash. Each case was loaded separately:

- Recharge: clicked Fight -> rest receipt immediately, no move grid or player attack. Both HP values unchanged (78/1000), own PP40/0 unchanged, opponent PP39, recharge removed. `recharge-fight.png`.
- Dig: Enter on Fight -> move91, charging slot removed, own PP40/0 unchanged, opponent PP39. `dig-enter.png`, `dig-used.png`.
- Rollout: clicked Fight -> move205, counter1→2 and slot1 retained, own PP40/0 unchanged, opponent PP39. `rollout-fight.png`, `rollout-used.png`.
- Uproar: Enter on Fight -> move253, final counter and lock removed, own PP40/0 unchanged, opponent PP39. `uproar-enter.png`, `uproar-used.png`.

Screenshots are saved under `build/ux-review/forced-actions/`. Some background captures omit the lower pane; `recharge-fight.png` and `uproar-used.png` show the complete interface. Save-state reads establish the command's exact turn/PP effects in addition to visible playback. No combat actions were performed on the real profile.

`/tmp/forced-action-build.log`: Release build succeeded. `git diff --check` passed; documentation links resolved. No commit or push was requested for this slice.

Installed `/Users/yunbeom/Applications/PokeAIlday.app`; deep/strict signature validation and build-product hash comparisons passed:

- `Contents/MacOS/PokeAIlday: fe592e8e71f0ccb22cc38e20951e0536904fc2e261a855610d2344f322992bb4`
- `Contents/Frameworks/PetDomain.framework/Versions/A/PetDomain: 45e1d51b03b7203866a9e1bf0127ffa1ca090097b07f06eabb8ae797625a11ab`
