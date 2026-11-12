> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Switch playback implementation

Spec: [HGSS switching](../specs/2026-11-09-hgss-switch-animation.md).

- [x] Compare source switches/Baton Pass and current replacement paths.
- [x] Add transaction-owned transition snapshots and optional capture-ball identity.
- [x] Implement recall/drag-out/send-out timeline and shared original ball sprite.
- [x] Verify domain/runtime/presentation variants, exceptions and reduced motion.
- [x] Build, exercise isolated native flow, save evidence and update current knowledge.

Evidence: [QA](../../qa/2026-11-09-hgss-switch-animation.md). Native E2E covers voluntary/fainted replacement; gym/forced/Baton cases use domain/render evidence, not native E2E. Exact original affine-task frame parity remains outside scope.
