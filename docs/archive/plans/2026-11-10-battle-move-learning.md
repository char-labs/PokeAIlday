> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Battle learning implementation

- [x] Inspect the existing reward/playback/learning guards and pinned original GetExpTask.
- [x] Add ordered level/stat/learning receipts and bounded in-battle move resolution.
- [x] Persist choices before inserting completion receipts; block ordinary advance on choices.
- [x] Embed original dialogue and summary UI in battle; retain outside-battle learning behavior.
- [x] Verify domain/runtime/UI fixtures and app build; document limits and install the test build.
