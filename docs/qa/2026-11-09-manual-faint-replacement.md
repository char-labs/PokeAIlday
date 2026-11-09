# Manual faint replacement verification

2026-11-09. Approved by the user's explicit request to choose a replacement rather than automatically deploying slot2.

## Change

Removed the two automatic in-battle `switchGym` dispatches from `finishLocalTurn`. A pending faint with living reserves now stays pending on `resumeFainted`; all-party defeat and out-of-battle healthy representative fallback keep their existing paths. Existing forced party picker and switch command handle the explicit choice, send-out, hazards, abilities and participation. Its visible keyboard selection now starts on a selectable healthy reserve instead of the disabled fainted slot.

## Executed checks

From `apps/macos`:

- Regression-first run of `HealthyRepresentativeFallbackTests` failed against the old automatic policy (six tests,25 issues), confirming the new expectations distinguish automatic deployment from pending choice. Log `/tmp/poke-manual-faint-red.log`.
- `xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetDomain -destination 'platform=macOS' test`:306 tests in59 suites passed. Log `/tmp/poke-manual-faint-domain2.log`. Updated the old automatic expectation in `LocalDefeatTests` to the approved manual policy.
- `GameSyncClientTests` selection `HealthyRepresentativeRuntimeTests`, `LocalGameRuntimeTests`, `LocalEntryTimingRuntimeTests`:12 tests in3 suites passed. Log `/tmp/poke-manual-faint-runtime.log`.
- `PetPresentation` selection `GymBattlePresentationTests`, `LocalBattleDialoguePresentationTests`, `LocalBattleIdlePresentationTests`, `HGSSSwitchTimelineTests`:16 tests in4 suites passed. Log `/tmp/poke-manual-faint-presentation.log`.
- `xcodebuild -workspace PokeAIlday.xcworkspace -scheme PokeAIlday -destination 'platform=macOS' -configuration Debug build`:BUILD SUCCEEDED. Log `/tmp/poke-manual-faint-app.log`.
- `git diff --check` and affected-document links passed.

Coverage includes wild/gym faint -> pending -> explicit third-member choice; dead/invalid choice and strike rejection during pending; unchanged opponent PP/weather; participant IDs only for actually deployed members; restart/retry without faint/send-out replay; chosen switch persistence; entry-hazard faint requiring a second explicit choice; no-survivor blackout; simultaneous gym KO with another opponent; simultaneous final KO with existing healthy desktop fallback.

## Native evidence

An isolated in-memory fixture used the real `HGSSBattleScene` and `HGSSGymPartyPicker`, plus the real TrainerGame commands. After `resumeFainted`, Pidgey remained fainted/active, slot1 was disabled and both healthy reserves were selectable. Clicked slot3 Charmander instead of slot2 Squirtle. AX state changed to Charmander/send-out text. `build/manual-faint-qa/native-receipt.json` confirmed:

```
active: Charmander
awaitsPlayerSwitch: false
opponentPP: 40
sendOut: [Charmander]
```

The fixture did not use real saves, token monitoring, accounts or notifications. Its temporary process was stopped and its app bundle unregistered/moved to Trash after verification. This verifies the picker interaction and domain selection, not a live installed-app KO battle or a separately exercised keyboard E2E.

## Installation

Following the session's installation instruction, replaced `~/Applications/PokeAIlday.app` with the verified Debug build and relaunched it. Deep/strict codesign verification passed; installed launcher/debug-library SHA256 matched the build product. Observed the real app's Pidgeotto desktop pet after relaunch. Previous bundle moved to Trash. Real save files were not replaced with fixtures, and unrelated current test folders/processes were left alone.

No API/server changes, schema migration, commit or push. The complete multi-module macOS suite was not repeated; the full domain suite and targeted runtime/presentation checks above are the actual evidence.
