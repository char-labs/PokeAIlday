> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Blackout implementation checklist

[Spec](../specs/2026-11-09-hgss-blackout.md)

- [x] Research source defeat script, palette task, money loss and return task; inspect current behavior.
- [x] Add defeat receipts and unified atomic wild/gym recovery.
- [x] Implement two-stage palette transition, rescue/recovery pages and input locking.
- [x] Add domain/runtime/timeline/render regression checks.
- [x] Build and run isolated native defeat/recovery flows; update docs and save evidence.

[QA evidence](../../qa/2026-11-09-hgss-blackout.md). Initial run: native E2E was blocked by window/AX lookup failure despite granted permissions. The follow-up below closes that item.

Build/install, all7 test schemes, final targeted rechecks and renderer evidence complete. The initial native E2E blocker was resolved in the follow-up below.

2026-11-09 follow-up: fresh Debug native wild/gym defeat, recovery and gym retry observed; prior window blocker resolved by targeting the game-panel window ID. [Follow-up evidence](../../qa/2026-11-09-battle-follow-ups.md). Earlier blocker notes describe the previous run.
