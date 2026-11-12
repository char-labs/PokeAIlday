> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Status dialogue repair

Spec: [HGSS status result dialogue](../specs/2026-11-08-hgss-status-dialogue.md).

- [x] Compare original status scripts, controller gates and message IDs.
- [x] Add regression for repeat Poison Powder and direct/secondary status matrix.
- [x] Implement source-based failure/success pages and delayed badge snapshots.
- [x] Verify PP/turn/residual/next-menu flow in actual isolated native battles.
- [x] Run relevant tests/build, save evidence and update current knowledge.


Verification: [QA evidence](../../qa/2026-11-08-hgss-status-dialogue.md). Final Release build and deep signature validation passed. Installed canonical app uses the same PetDomain binary hash as the built Release. No audio assets were added. No commit/push was requested for this repair.
