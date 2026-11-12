> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Desktop pet drag and original encounter alert

Status: Verified (2026-11-09)

Approval: user requested click-only opening, an original HGSS/SS exclamation, visibility on white backgrounds and removal of the main-menu `화면으로` action.

- A drag reaching the existing5-point gesture threshold moves the pet and excludes the tap gesture. Releasing after a drag must neither open nor close the panel. A subsequent short click and explicit accessibility button activation still work. The pet surface has one exclusive drag-or-tap gesture rather than a native Button combined with a simultaneous drag.
- Replace the system-font exclamation and separately attached white triangle with the original HGSS field emote texture, at2× integer scaling. Keep original alpha, complete outlined tail, no added background/shadow. It must fit the existing144×144 pet surface and remain legible on white/dark surfaces.
- Hide `화면으로` while the main menu is shown; keep ordinary-screen `메뉴`, Esc, footer return and close behavior.
- No pet-size, battle, save schema or audio policy changes.

Evidence chain for the asset: movement75 (`MOVEMENT_EMOTE_EXCLAMATION`) -> `MapObjectMovementCmd075_Step0` -> `ov01_02200540(...,0,1)` -> emote resource loader `ov01_02200260`, field archive103(`files/a/1/0/3`), texture member17(`sisen_ef`,16×16). Pinned pret source: `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`.

Checks: real bundled asset alpha/bounds and light/dark render, drag-tracker regressions, Release build, isolated native drag/drop/click and main-menu QA. Canonical impact: `docs/domain/local-single-player.md` and `ASSET_SOURCES.md`.

Evidence: [QA report](../../qa/2026-11-09-pet-drag-and-alert.md). All acceptance criteria verified by bundled asset checks and native interaction; no battle or save-policy changes.
