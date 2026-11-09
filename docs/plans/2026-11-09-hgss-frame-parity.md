# Full-frame timing and particle correction

- [x] Reproduce original/app command, particle and audio-wait timing with explicit units and matched presentation RNG.
- [x] Correct proven shared timing/state defects with regression evidence.
- [x] Render complete app timelines and compare all ticks with original captures; report masks/coverage and unresolved differences.
- [x] Expand attributable context coverage after shared corrections, run relevant checks and update current docs.

Evidence: [full-timeline QA](../qa/2026-11-09-hgss-frame-parity.md). Complete timeline comparison is scoped to24 selected contexts; full467-move pixel acceptance remains open.

Remaining acceptance: three unresolved state-tick mismatches, BG return/fade and sprite-edge pixel differences, exact SE/cry wait metadata and complete467-move frame parity. These are retained as open findings rather than a Verified spec.

## Continued causal wait correction

- [x] Trace native palette registers and identify opcode45's shared argument-bank writes.
- [x] Reproduce Supersonic's delayed return (app80 vs original55) and replace conservative particle lifetime waits with deterministic completion from the already-issued script prefix. Reuse the existing particle simulator and callback configuration; do not fit offsets to captured frames.
- [x] Compare palette/return timelines and state captures again, then run presentation regressions and record remaining rasterization/wait gaps.

Continued evidence: shared native argument registers and causal waits corrected;554 picture sheets match canonical ROM pixels. Three state mismatches are proven busy native queue snapshots, not certified completed ticks. Exact SE/cry spans, rasterizer edge/plane phase and all467 full-timeline pixel acceptance remain open.

## Full default-variant audit

- [x] Rebuild the controlled OrbStack reference and clear menu-only picture motion before direct playback.
- [x] Measure display timing by layer, verify the Flail rotation callback order, and apply the measured SE and Kanto cry timing.
- [x] Compare all 467 default-variant moves on both sides. All 934 contexts and 78,747 app ticks have comparison evidence.
- [ ] Resolve remaining pixel differences, including the Megahorn backdrop, Giga Impact and Assist. Verify alternate variants separately.

[Full comparison and residuals](../qa/2026-11-09-hgss-frame-parity.md#full-default-variant-comparison-result)
