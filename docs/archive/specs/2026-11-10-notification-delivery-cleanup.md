> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/operations/game-notifications.md](../../operations/game-notifications.md), [docs/domain/battle/invitations.md](../../domain/battle/invitations.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Notification delivery and stale encounter cleanup

Status: Verified within [recorded evidence and limits](../../qa/2026-11-10-notification-delivery-cleanup.md). Approved repair scope — user requested diagnosing and fixing missing banners and accumulating notifications; separately approved allowing notifications during display mirroring/sharing.

Observed root causes:
- macOS usernoted/NotificationCenter logs explicitly report `interruptionSuppression: silence`, `resolutionReason: display shared`, and `canDisplayWhileCenterIsClosed: false` for PokeAIlday. Per-app desktop/sound permissions were already enabled. Global display-sharing notification suppression was enabled.
- Coordinator retires resolved growth/invitations but has no encounter lifecycle cleanup; local ledger retained21 encounter routes after earlier encounters ended. Startup does not reliably observe unchanged local game state.

Repair:
- Apply the user's approved global setting through System Settings; do not bypass Focus with time-sensitive/critical alerts or add APNs.
- Remove delivered/pending app-owned encounter notifications when that encounter ends or is superseded, including startup/restart. Preserve an unresolved current encounter and dedup history; do not resend historical notices.
- Retire both event-key and opaque-ID route entries; keep persisted route pruning consistent with OS removal. Cancel retry eligibility for retired notices.
- Serialize encounter delivery with existing game observation queue so resolution cannot be overtaken by a delayed encounter send. Remove a delivered request if its route was invalidated while delivery awaited.
- Preserve privacy-safe wild copy, local-only token handling, game saves, account isolation and original permission/baseline policies. No permanent test-notification button.

Verify fake transport regressions for resolution/supersession/restart/current-pending retention, route alias cleanup, delivery completion races and dedup; runtime startup observation and fake transport ordering; targeted tests/build; real macOS banner evidence with a test-only diagnostic app using the installed bundle identity, then restore registration/remove the diagnostic notice. Do not replace real save data with fixtures.

Docs: docs/operations/game-notifications.md and original notification spec. Plan: ../plans/2026-11-10-notification-delivery-cleanup.md.
