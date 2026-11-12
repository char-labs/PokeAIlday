> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# All-move completion checklist

- [x] Audit source palette/transition and renderer coverage for467moves, bothactors.
- Deferred by user: export/playback audio; preserve tooling and silent timing metadata only.
- [x] Audit Korean dialogue and participant XP; maintain eligibility boundaries.
- [x] Bridge local faint feedback without reviving the opponent during XP pages.
- [x] Validate targeted tests, full macOS checks, silent Release and isolated native wild-battle UI evidence; see QA record.

Specification: [approved scope](../../specs/2026-11-07-all-move-completion.md).
- [x] Implement31 remaining damage rules and timing hooks.
- [x] Implement27 remaining support rules and temporary battle forms.
- [x] Implement31 remaining control rules and switch/residual hooks.
- [x] Verify every catalog rule eligibility with actual behavior, including source failure conditions.

## Audio deferred — 2026-11-08 user decision

Audio playback is outside the current release scope. Do not bundle WAV/SDAT files in the app or DMG. Preserve the exporter and dormant playback code for future work; generated clips live only in ignored `build/hgss-deferred-audio`. The shipping `HGSSMoveTiming.json` retains script wait lengths without audio playback. This decision supersedes earlier audio completion checklist items.
