> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Battle experience playback and exit

Status: Verified (2026-11-09)

Approval: user requested visible XP fill followed by battle-ending fade-out.

## Acceptance

- Preserve existing XP formula, participation split and atomic save; playback never grants XP again.
- Each recipient's experience page animates its HUD rail, including a benched participant, without swapping its sprite into the battlefield. Show the initial rail/level first, hold a completed rail briefly at each level boundary, then continue the next rail and settle at the awarded value.
- Finish XP animation before dialogue can advance. Keep result/leader/prize/badge pages in order. Append one automatic black fade after the final result page, then leave the battle scene.
- Intermediate gym KOs do not exit. Capture/escape/forfeit end with the same exit fade; all-party defeat keeps its existing blackout sequence. Reduced Motion settles XP immediately and uses a minimal fade.
- Commands cannot run during playback. Saving/reopening preserves the committed result and never re-awards XP.

## Motion and constraints

Experience is the focal feedback: linear rail movement, 36–90 frames per level segment, 12-frame full-rail hold. Exit covers both battle screens in 24 frames at 60 Hz. Use absolute clock deadlines and existing pixel HUD. No sound assets, new rewards, save migration or server changes.

Current implementation animates only the active participant with a modulo rail and no ending transition. Read [existing XP policy](2026-11-07-battle-feedback-and-experience.md). Plan: [implementation](../plans/2026-11-09-battle-experience-exit.md). Canonical impact: `docs/domain/local-single-player.md`.

Evidence: [QA report](../../qa/2026-11-09-battle-experience-exit.md); all acceptance criteria covered by focused tests and isolated native playback. Final Release succeeded alongside the rampage follow-up.

## November 10 learning checkpoint refinement

The per-level XP rail now pauses for level/stat pages and move learning before continuing the remainder. These blocking learning receipts precede the existing result and exit. See [battle learning](2026-11-10-battle-move-learning.md).
