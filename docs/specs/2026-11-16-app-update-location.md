# Change spec: update tracking and "Move to Applications"

Status: Implemented; not yet released or verified from a real DMG
Owner: char-yb
Approval: 2026-11-16 user request "옮기기 버튼이랑 업데이트 이벤트 명세부터 보여줘. 그리고 자동으로 트래킹되도록 수정해줘" approves Slice 1 including the added analytics collection. Slice 2 approved 2026-11-16: "옮기기 버튼 명세대로 진행해줘"; changed the same day to one-press move-then-update: "2번으로 진행해줘".
Current contract: [app updates](../operations/app-updates.md), [macOS privacy](../operations/macos-privacy.md)

## Change and acceptance

A user on another Mac pressed **업데이트** on 0.1.11 and got Sparkle's English error "can't be updated because it was opened from a read-only or a temporary location". Sparkle replaces the running bundle in place, so it refuses when the app runs from a mounted DMG or from a translocated copy (a quarantined app launched without being moved). Sparkle 2 source (`SPUBasicUpdateDriver.m`) shows this exact text is the read-only-volume branch that is not translocated, so that user ran the app straight from the mounted DMG; a translocated copy gets a different text ("can't be updated if it's running from the location it was downloaded to"). The app neither warns about this nor records it, so its frequency is unknown. The goal is that the user never has to visit the website to recover.

### Slice 1: update events (implemented)

Recorded through the existing analytics recorder, only in builds with analytics enabled.

| Event | When | Properties |
| --- | --- | --- |
| `app_update_shown` | The update panel shows a target release, once per target build per launch | `targetBuild`, `required`, `canReplace` |
| `app_update_started` | The user presses **업데이트** | `targetBuild` |
| `app_update_failed` | An install the user started ends in the failed stage | `targetBuild`, `failedStage` |
| `app_update_completed` | First launch whose build number is higher than the previous launch | `fromBuild`, `targetBuild`, `inApp` |

- `canReplace` is false exactly when Sparkle refuses: the bundle is on a read-only volume (`statfs` `MNT_RDONLY`, the same test as `SUHost.isRunningOnReadOnlyVolume`). That covers a mounted DMG and a translocated copy. A folder that merely needs an administrator password, such as `/Applications` for a standard user, is not this case; Sparkle asks for authorization there.
- `failedStage` is the last working stage (`checking`, `downloading`, `validating`, `extracting`, `preparing`, `installing`).
- `inApp` is true when **업데이트** was pressed for that build before the relaunch; false means a manual reinstall.
- Cancelling or dismissing a download is not a failure. The first launch after this change only stores the build number.
- Non-goals: sending error text, bundle paths or any new identifier; tracking update checks that find nothing.

### Slice 2: update from a read-only location (implemented)

- When `canReplace` is false the button stays **업데이트**; the panel shows, instead of the release notes and the English Sparkle error:
  - ko: "업데이트하면서 앱을 응용 프로그램 폴더로 옮겨요. 앱이 다시 시작돼요."
  - en: "Updating moves the app to your Applications folder. The app will restart."
- The moved copy continues the same update through Sparkle on its first update check, without another press. It tries once: the remembered target build is cleared on that check, and it is not set when the move fails.
- Pressing **업데이트** there saves the game (same step as before an update), copies the running bundle to `/Applications/PokeAIlday.app`, clears the quarantine attribute on the copy, verifies the copy's code signature, launches it and quits. It falls back to `~/Applications` when `/Applications` is not writable.
- If an app already exists at the destination: replace it only when its bundle ID matches and its build is not newer; otherwise show a message and change nothing.
- On any failure the running app keeps working, nothing is deleted, and a short message explains that the app can be dragged to Applications by hand.
- The original (DMG or Downloads copy) is left in place; the app does not delete or eject it.
- Also: `build-dmg.sh` adds an `Applications` symlink to the DMG so a first install is a drag.
- Events: `app_move_started`, `app_move_completed` (next launch from a replaceable location), `app_move_failed` (`reason`: `copy`, `signature`, `existingNewer`, `launch`, `save`). They replace the update events while `canReplace` is false; the moved copy then records `app_update_started` when it continues.
- The prompt appears only in the update panel, not on first launch (default chosen; a user with nothing to update is not interrupted).
- A translocated copy takes the same path: its volume is read-only too.
- Reach limit: users already running an old build from such a location cannot receive this through the in-app update. The only in-app channel to them is the release-notes text in `latest.json`.

## Constraints and open decisions

- Privacy: Slice 1 adds product-usage events about the update flow. Recorded in [macOS privacy](../operations/macos-privacy.md); no error text, path, account or new ID.
- The signed-feed and artifact validation rules in [app updates](../operations/app-updates.md) are unchanged; a moved copy is the same notarized bundle.
- Open: whether to add the one-line hint to `latest.json` notes for users who are already stuck on an older build.

## Evidence and completion

- Targeted checks and acceptance evidence: `AppUpdateAnalyticsTests` (location failure reported as `location` without the error text, stage failure, cancel not a failure, completion once) and `AnalyticsValueLabelTests` pass in the `GameSyncClientTests` scheme; `AppUpdateCoordinatorTests` covers move-instead-of-Sparkle, the moved copy continuing the update exactly once, a failed move that keeps the app running, and `AppRelocator.install` (signature refusal leaves the folder empty, same app replaced, different or newer app untouched); `PetPresentation` 515 tests pass; the app target builds (2026-11-16).
- Verification scope/date and skipped checks: events were not observed arriving in Mixpanel. The move was not run end to end from a mounted DMG (it would replace the release app in `/Applications` on the development Mac), so the panel text, quarantine clearing, signature check against a notarized build and relaunch are unverified. The DMG symlink is unverified until the next `build-dmg.sh` run.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [macOS privacy](../operations/macos-privacy.md), [app updates](../operations/app-updates.md).
- Unresolved follow-ups and their active destination: end-to-end check from the next release DMG on a second Mac or user account (this spec); Mixpanel Lexicon names for the seven events.
