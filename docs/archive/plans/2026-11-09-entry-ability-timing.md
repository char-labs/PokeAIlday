> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Entry ability timing implementation

1. [x] Reproduce start and forced-switch delay with domain regression tests.
2. [x] Resolve entry abilities at the command's entry boundary; retain idempotent combat fallback.
3. [x] Sequence initial entrance before receipt playback and block premature acknowledgement.
4. [x] Run domain/runtime checks, build and isolated native QA; update spec evidence.
