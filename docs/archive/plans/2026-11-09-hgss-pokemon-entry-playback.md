> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# HGSS Pokemon entry playback checklist

Spec: [entry playback](../specs/2026-11-09-hgss-pokemon-entry-playback.md).

- [x] Inspect current APNG playback and original Mewtwo poses.
- [x] Obtain approval of the proposed spec.
- [x] Trace original species script records and battle motion callers; export pinned data.
- [x] Add regression coverage and explicit entry playback state for all supported species.
- [x] Integrate initial encounter and replacement playback with cancellation and reduced motion.
- [x] Validate targeted tests, build and native renderer/source reference comparisons; update current knowledge and QA.

Evidence: [QA](../../qa/2026-11-09-hgss-pokemon-entry-playback.md). Source-data reconstruction and offscreen native rendering verified; live app/emulator frame parity and hide/reopen race were not tested.
