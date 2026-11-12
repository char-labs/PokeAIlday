> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/guides/macos-controls.md](../../guides/macos-controls.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Party status and recovery implementation

Spec: `docs/specs/2026-11-04-party-status-and-recovery-design.md`

- [x] Research the original HGSS manual and retain the existing DS-sized pixel UI.
- [x] Add party summary tabs for condition, stats/IVs and move PP.
- [x] Extract shared server eligibility for HP, status and PP medicine.
- [x] Add authenticated target/move eligibility endpoint and API contract.
- [x] Validate explicit owned targets and apply effects transactionally.
- [x] Add loading, disabled reasons, selection, retry and post-use refresh to macOS.
- [x] Test no-effect/fainted targets, ownership, stock and selected move behavior.
- [x] Complete final API/macOS/build and contract checks.

App launch and interactive screenshot verification are excluded by the user's
standing instruction. Visual fidelity is based on reference research and source
layout review, not a claim of a pixel-identical rendered replica.
