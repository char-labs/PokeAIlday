> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Fainted battle/desktop display fix

[Spec](../../specs/2026-11-09-fainted-battle-idle.md)

- [x] Diagnose fallback and desktop activity paths; compare HGSS faint/replacement scripts.
- [x] Keep fainted sprites/HUD hidden in resting/reopened scenes and correct prompt.
- [x] Apply user-requested healthy representative/automatic battle fallback, including restart and hazard chains.
- [x] Verify domain/runtime and targeted timeline/render regressions.
- [x] Inspect final native fallback and corrected opponent faint playback; install final build.

Evidence: [QA](../../qa/2026-11-09-fainted-battle-idle.md). Native capture required explicit window identity and foreground restoration.
