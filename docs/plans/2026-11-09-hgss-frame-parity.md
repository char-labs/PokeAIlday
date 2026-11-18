# Full-frame timing and particle correction

- [x] Reproduce original/app command, particle and audio-wait timing with explicit units and matched presentation RNG.
- [x] Correct proven shared timing/state defects with regression evidence.
- [x] Render complete app timelines and compare all ticks with original captures; report masks/coverage and unresolved differences.
- [x] Expand attributable context coverage after shared corrections, run relevant checks and update current docs.

The initial comparison covered 24 selected contexts. The full audit below records the expanded scope. [Full-timeline QA](../qa/2026-11-09-hgss-frame-parity.md).

The initial audit reported three mismatched state ticks, background transition and sprite-edge differences, and incomplete sound timing measurements. Later results are recorded below.

## Continued causal wait correction

- [x] Trace native palette registers and identify opcode45's shared argument-bank writes.
- [x] Reproduce Supersonic's delayed return (app80 vs original55) and replace conservative particle lifetime waits with deterministic completion from the already-issued script prefix. Reuse the existing particle simulator and callback configuration; do not fit offsets to captured frames.
- [x] Compare palette/return timelines and state captures again, then run presentation regressions and record remaining rasterization/wait gaps.

The shared native argument registers and waits were corrected, and 554 picture sheets matched the reference pixels. The original queue was busy at the three state snapshots. The later audit covers sound timing and the default visual branches.

## Full default-variant audit

- [x] Rebuild the controlled OrbStack reference and clear menu-only picture motion before direct playback.
- [x] Measure display timing by layer, verify the Flail rotation callback order, and apply the measured SE and Kanto cry timing.
- [x] Compare all 467 default-variant moves on both sides. All 934 contexts and 78,747 app ticks have comparison evidence.
- [x] Resolve the recorded default-variant differences in the controlled comparison. Use the separately seeded Assist report for move 274.
- [x] Check the second animation branch for the 22 moves whose scripts select it. The 2026-11-18 report covers both directions, 44 cases and 3,210 samples.
- [ ] Extend coverage to other species, seeds and battle outcomes. Record HUD, dialogue and complete turn flow separately from the masked stage measurements.

[Current comparison scope and results](../qa/2026-11-09-hgss-frame-parity.md#2026-11-18-branch-and-battle-verification)
