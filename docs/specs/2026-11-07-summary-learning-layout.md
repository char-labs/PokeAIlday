# HGSS summary, pet size and move learning

Status: approved user request; implemented and verified for the scoped layout/learning changes. Full original game parity remains open.

## Requested and observed

User screenshot shows evolution button above a fixed384px summary, causing the summary's top/bottom controls to clip. Summary art wrongly shares the desktop evolutionary reduction. User requests a modest pet enlargement, consistent evolution proportions, all-screen layout review and researched original HGSS move-learning UI.

## Decisions

- Keep the existing512×384 normal canvas and HGSS chrome. Fix content overflow and stale native host sizes; do not crop controls to fit.
- Place pending evolution within summary's existing footer action, and only show the outside action on the flexible main menu.
- Desktop sprite canvas120×112 (previous104×96), with144×144surface for alert/bounce padding. Preserve native reference/evolution-area sizing across151species.
- Summary uses original80px HGSS front art at2× (160pxcanvas), independently from desktop scaling and party icons.
- Move learning uses a bounded full game canvas, compact choice menu, dialogue progression and a move-selection/detail screen. Preserve pending decisions and existing learning callbacks. No native macOS confirmation dialog or nested stack of popovers.

## Acceptance

- [x] All summary tabs and footer visible with pending evolution; normal→battle→normal cannot leave stale frame/scale.
- [x]151species remain in bounds; every evolution has larger displayed area; latest desktop enlargement is approximately15–17% linear over the104×96canvas.
- [x] Original references and source layout findings recorded for learning UI.
- [x] Learning offer, replacement choice, cancel/decline, keyboard and confirmation validated with actual screenshots and callbacks.
- [x] New build launched; real save preserved.

## Evidence

- PetPresentation206tests/40suites passed: `/tmp/hgss-layout-verified-tests.log`. Includes151species/evolution-size constraints, shell normal→battle→normal hosting geometry, learning keyboard/decision state, committed-result receipt pages and all3summary tabs with evolution+status+item.
- Actual isolated QA app captures: `build/ux-review/hgss-summary-learning/`. `03-summary-evolution.png` shows the reported Lv16pending-evolution case with full header/footer and larger original-canvas art. `06-learning-step-3.png` shows original-map10replacement layout. `07-confirm-learn-2.png` and `08-completion-2.png` show separate completion pages.
- QA persisted moves `[33,45,22,73]`→`[77,45,22,73]`, pending queue empty. Real profile preserved.
- Source artwork: pinned pret `files/a/1/6/2`, char2/palette0/screen10. Exporter `scripts/export-hgss-summary-artwork.py` records source commit/archive/PNG hashes;256×192visibleDScrop, rendered2×.
- Original learning flow: https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/src/battle/battle_command.c#L6317 . Summary graphics loader: `asm/unk_02088288.s`, `sub_020887C4`.

The artwork and row geometry are original assets. Current font, corner selection marks and exactYes/Nopixel positions are adaptations; comprehensive per-frame original battle parity is not complete. Physical multi-monitor screen-switch behavior was not exercised; native host transition geometry was tested.

Final build: `/tmp/hgss-summary-final-build.log` BUILD SUCCEEDED. Signature verified; canonical `~/Applications/PokeAIlday.app` relaunched and left on the real IvysaurLv17 summary. `10-real-profile-summary.png` confirms full controls and current pet sizing.

Follow-up pet enlargement: Presentation270 tests passed and Release GUI measured144×144pet surface. Charizard and the evolution-size render are captured in `build/ux-review/hgss-motion-completion/`. Later motion ports remain in progress; see [completion follow-up](../qa/2026-11-07-hgss-motion-completion.md).

2026-11-08 follow-up: [party/confirmation repair](2026-11-08-party-icons-and-learning-confirmation.md) fixes summary offering an uncommittable choice during active battle and unconditional No reset. Pending decisions wait until battle receipts finish. Battle switch and recovery party cards share the regular party menu icons.
