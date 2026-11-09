# Notification delivery and cleanup verification

2026-11-10. Scope: missing macOS banners and stale local encounter notices. No API/APNs/backend changes.

## Diagnosis and OS repair

Read-only per-app settings showed desktop alerts, Notification Center, temporary banner style and sound already enabled. Notification permission alone does not ensure a visible alert ([Apple documentation](https://developer.apple.com/documentation/usernotifications/unnotificationsettings/alertsetting)).

Before repair, actual `usernoted`/`NotificationCenter` logs for `com.pokeailday.macos` recorded:

- `interruptionSuppression: silence`
- `resolutionReason: display shared`
- `canDisplayWhileCenterIsClosed: false`, `visibility: [history, alert, muted, ...]`

The user separately approved switching global Notifications > “디스플레이를 미러링하거나 공유할 때” from “알림 끔” to “알림 허용”, after being told other apps' notifications may also appear during sharing. Changed through native Settings and observed the new value. Did not change app alert style, Focus policies or add time-sensitive/critical bypasses.

A test-only signed helper used the same bundle identity and real SystemGameNotificationTransport to register a privacy-safe diagnostic notice. Real settings returned authorization2/alertSetting2/alertStyle1/soundSetting2 and scheduling succeeded. After the OS setting change, logs recorded `interruptionSuppression: none`, `canDisplayWhileCenterIsClosed: true` and `displaying as banner` for the diagnostic identifier. Logs: `/tmp/poke-notification-after-sharing.log`; pre-change `/tmp/poke-notification-system.log`.

The CUA binding for NotificationCenter exposed a calendar widget rather than the transient banner window; no successful banner screenshot or audible-sound observation is claimed. The legacy DB `presented` bit remained0 even for the notice logged as displaying a banner, so that bit is not treated as a definitive visible-banner metric on this OS version.

## Application repair

Before repair, the local ledger held21 encounter events/42 route entries while only one encounter was pending. Observe handled growth retirement but not encounter retirement.

- Observe now retires ended/superseded encounter notifications, including startup, preserving an unresolved current encounter.
- Retirement removes both event-key/opaque-ID aliases and stale retry eligibility.
- Late delivery whose route was retired is removed again instead of leaving a stale OS notice.
- Local startup always observes saved game state; encounter delivery shares the existing ordered notification task chain with state observations.
- Retained existing baseline/no-burst, permission, privacy-safe copy, account isolation and recent-history dedup policies.

## Tests and build actually run

- Corrected-fixture pre-fix GameNotifications run:7 tests,4 expected regression issues (resolved/stale encounter cleanup and routing). `/tmp/poke-notification-red2.log`.
- `xcodebuild -workspace PokeAIlday.xcworkspace -scheme GameNotifications -destination 'platform=macOS' test`:8 tests passed, including current-encounter retention, retirement/restart/opaque routing, late delivery invalidation, original growth/invitation/dedup cases. `/tmp/poke-notification-green.log`.
- After `tuist generate --no-open`, `GameSyncClientTests` selection LocalNotificationRuntimeTests/LocalGameRuntimeTests/LocalCaptureRuntimeTests/HealthyRepresentativeRuntimeTests:13 tests passed. New runtime case verifies startup cleanup without old notification burst, preserving the current pending encounter, and removal after explicit battle start. `/tmp/poke-notification-runtime.log`.
- Final PokeAIlday Debug build succeeded. `/tmp/poke-notification-app.log`.
- `git diff --check` and changed spec/plan links passed. Full unrelated macOS modules/API suites were not repeated.

## Installation and real retained state

Replaced `~/Applications/PokeAIlday.app` with the verified Debug build and relaunched. Deep/strict codesign verification passed; installed debug library and GameNotifications framework SHA256 matched build outputs. Observed the actual Pidgeotto desktop pet after relaunch. Prior app moved to Trash.

Reading CFPreferences after restart confirmed21 encounter events/42 route entries reduced to one current encounter/two route aliases. Seen-history count stayed36 for deduplication. Actual OS notification storage held one pending-current notice and zero diagnostic notices. `build/notification-qa/cleanup-result.json` records counts only, not raw save or notice bodies.

Both diagnostic helpers terminated; their temporary bundle was unregistered/moved to Trash and installed-app registration restored. Real game saves were not replaced with fixtures; other apps' notifications, existing unrelated test processes and build caches were not deleted. No permanent test button or diagnostic source was added to the product. No commit/push performed.
