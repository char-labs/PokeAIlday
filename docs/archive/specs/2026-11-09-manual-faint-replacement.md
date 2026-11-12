> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Manual replacement after a battle faint

Status: Verified within [recorded evidence and limits](../../qa/2026-11-09-manual-faint-replacement.md) on 2026-11-09. Approved intent — user explicitly requested selecting the next Pokemon instead of automatically deploying party slot2.

This supersedes the automatic in-battle replacement portion of [fainted battle/desktop policy](../../specs/2026-11-09-fainted-battle-idle.md). Other faint visuals, battle-ending behavior and out-of-battle healthy representative selection remain intact.

## Observable behavior

- In local wild/gym battles, finish the faint dialogue/withdrawal, then display the existing forced party picker. Keep the fainted active ID until the user chooses a healthy reserve.
- No automatic switch command or default deployment occurs. Mouse or existing keyboard navigation/confirm chooses a living, non-active party member. Fainted/invalid choices do nothing.
- Forced choice consumes no extra opponent move, PP, weather/residual tick or combat turn. Keep existing send-out, entry hazards/abilities and XP participation rules for the chosen member.
- If entry damage faints the chosen member, return to the picker for another explicit choice. If none survive, use the existing blackout/recovery flow.
- Simultaneous KO with another gym opponent still requires choosing the player's next member. If the battle has ended, retain existing healthy desktop representative fallback without sending it into an empty field.
- Persist the existing pending-faint state. Reopening/retry keeps the choice pending without automatic selection, replayed faint/send-out, RNG consumption or repeated entry effects.
- Preserve voluntary/Baton switches, forced-out move rules, schema, privacy and online contracts.

## Verification

Domain: wild/gym faint -> wait -> choose third; invalid choices; pending restart; hazard re-choice/blackout; simultaneous gym/final KO. Runtime: save/load/retry remains pending and chosen switch is saved without duplicate/opponent action. Presentation: existing forced picker and keyboard selection; inspect an isolated native fixture after faint playback. Targeted tests, app build, scoped diff and links.

Plan: [implementation checklist](../../plans/2026-11-09-manual-faint-replacement.md). Update docs/domain/local-single-player.md and superseded current specs.
