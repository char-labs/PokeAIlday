# Per-hit playback correction

- [x] Add immutable per-hit state to the existing local playback receipt, with failing behavior tests.
- [x] Replace fixed-two/variable damage multiplication with bounded per-hit resolution and original stop conditions.
- [x] Consume the ordered receipts in native playback without additional dialogue advances.
- [x] Test HP/PP/substitute/KO/contact and both sides; run domain checks and presentation compilation.
- [x] Verify native isolated QA app, inspect diff and update current docs/evidence.

[Validation and limits](../qa/2026-11-09-hgss-multi-hit-playback.md). Continuous native video and full original particle/frame parity remain open; sampled native controls/effects and automated exact hit sequencing are recorded separately.
