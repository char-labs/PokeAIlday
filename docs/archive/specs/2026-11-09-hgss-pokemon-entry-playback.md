> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# HGSS Pokemon entry playback

Status: Verified within the source-data/native-renderer scope documented in QA; approved by user on 2026-11-09.
Last verified against code: 2026-11-09. Live app/game-video parity remains outside verified evidence.
Related plan: [implementation checklist](../plans/2026-11-09-hgss-pokemon-entry-playback.md).

## Intent and evidence

User reports Mewtwo entry differs from HeartGold and requests the same correction for other Pokemon.
The original male Mewtwo front sheet at pret/pokeheartgold revision e1d5a4606640e31c44d36714ad0b5cdd9c8763fd contains two 80x80 poses. The captured raised-arm pose matches its second pose; this is not evidence of an incorrect species image.
Current HGSSBattleSpriteStore selects PokeAPI APNGs; SpriteAnimation.image loops by elapsed time. BattleEntranceTimeline ends at 54 ticks and adds generic bounce. Original src/pokepic.c Pokepic_RunAnimInternal instead consumes a bounded script with durations, loop counters and x offsets, then resets pose and x offset to zero. Full species entry motion and its caller still require tracing; this inspection does not establish exact original-frame parity.

## Approved behavior and acceptance criteria

- Apply one original-data-driven entry playback path to all supported Kanto species 1–151; no Mewtwo-only override.
- Export pinned original species scripts and front/back pose data with provenance. Trace battle caller and additional motion commands before claiming a complete entry reconstruction.
- Preserve per-species frame order, durations, bounded loops and offsets, and wait for completion before removing entry state. Restore original base pose and zero entry offsets on completion.
- Idle and attack scenes must not restart entry animations through shared sprite ticks. Initial encounters, player send-out and opponent replacements use explicit entry clocks.
- Cancellation on encounter replacement or leaving battle must not apply stale frames. Reduced motion uses the stable base pose and existing shortened flow.
- Missing or unsupported original data falls back to static art and records the limitation in QA; do not invent an original animation.
- Preserve battle state, save behavior, input ordering, privacy and existing unrelated working-tree edits. No API or save-schema changes.

## Documentation impact

Update docs/domain/local-single-player.md and affected current entry/switch specs only after implementation; preserve existing changes. Record species coverage and native comparison evidence under docs/qa/.

## Verification

Test original-script termination, loop/duration semantics, base-pose restoration, all 151 records, cancellation, reduced motion and separation from attack ticks. Run targeted macOS tests and build through existing Make targets. Compare native Mewtwo entry plus representative short, long, looping and back-facing entries with source-derived reference frames. Review diff and diff --check. No checks are claimed passed by this draft.

## Change record

2026-11-09: Investigation and proposal; original pose sheet inspected, playback mismatch identified. User approved implementation on 2026-11-09.

## Implementation evidence

`HGSSPokemonEntry` reads finite per-species pose/motion samples from bundled JSON and crops original80×80 poses from pinned160×80 sheets, including available female art. `BattleAnimationFrame` owns independent optional player/opponent entry ticks. Initial encounter and send-out durations wait for both original tracks; idle and move clocks select stable art. Gym introduction follows with the same species tracks. A playback identity prevents an interrupted entrance from clearing a replacement entrance.

The exporter uses the matching Platinum C interpreter at62bdaacdca6c56a6a396f3e9911e2f922b79bba8, cross-checked against HGSS asm/unk_02016EDC.s:34-opcode dispatch, transform parameter table, fixed-point curves, delay and reset behavior. All animation programs and species records are HGSS NARC90/NARC180. Source pins and hashes accompany exported assets. Trigonometric values reconstruct the4096-entry fx16 lookup numerically; DS GPU rasterization and scheduler equivalence remain unclaimed. This is source-data reconstruction, not a captured ROM frame oracle.

[Verification record and limitations](../../qa/2026-11-09-hgss-pokemon-entry-playback.md).

2026-11-09: Implemented all151 front/back pose and motion programs, explicit entry clocks and completion waits; corrected first-draw timing and original back-sheet palette selection. Seven exporter tests,302 base-image comparisons, final420 presentation tests plus the completed467-move renderer check, platform suites, app build and repository checks passed within the QA scope. No claim of a clean rerun of the initial failed root Make invocation.
