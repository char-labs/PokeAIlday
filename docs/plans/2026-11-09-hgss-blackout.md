# Blackout implementation checklist

[Spec](../specs/2026-11-09-hgss-blackout.md)

- [x] Research source defeat script, palette task, money loss and return task; inspect current behavior.
- [x] Add defeat receipts and unified atomic wild/gym recovery.
- [x] Implement two-stage palette transition, rescue/recovery pages and input locking.
- [x] Add domain/runtime/timeline/render regression checks.
- [ ] Build and run isolated native defeat/recovery flows; update docs and save evidence.

[QA evidence](../qa/2026-11-09-hgss-blackout.md). Native E2E blocked by window/AX lookup failure despite granted permissions; keep final item open until observed.

Build/install, all7 test schemes, final targeted rechecks and renderer evidence complete. Final native E2E item remains open for the documented external AX/window blocker.
