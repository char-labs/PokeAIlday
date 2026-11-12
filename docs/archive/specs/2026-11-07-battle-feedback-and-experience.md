> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Battle feedback and experience

Status: Verified (2026-11-07). Approved by the user: existing growth plus battle XP.

## Accepted behavior

- Preserve existing token growth, normalized experience, current level and progress. No save migration.
- Calculate per-defeated-opponent experience from the pinned HGSS personal yields and growth tables. Divide among living Pokémon that entered against that opponent, then apply the trainer multiplier. Lv.100 participants count in the divisor but receive no experience.
- Convert raw battle XP into the existing normalized progress, retaining fractional raw carry. Token progress changes resynchronize that carry. Reset participation for each gym opponent; never award the same opponent twice.
- Show experience and level-up pages after fainting and before the next opponent or victory. Capture and escape grant no defeat XP.
- Select Korean postpositions from names, including names without final consonants.
- Render translucent technique geometry in the original DS opaque/translucent phases, preserving source depth.
- Show each actual stat-stage change on its own page with original common stat-up/down effects. Capped, blocked or missed changes show no success effect.

## Verification

Domain fixtures cover formulas, participation, repeated grants, caps, save compatibility, grammar and stat changes. Presentation fixtures cover depth and original stat effects. Build and isolated native-app checks establish visible behavior; renderer coverage alone is not complete original-frame equivalence.

Plan: [implementation](../plans/2026-11-07-battle-feedback-and-experience.md).
Canonical documentation impact: `docs/domain/local-single-player.md`.

Evidence: [QA checkpoint](../../qa/2026-11-07-hgss-motion-completion.md), all575 macOS tests passed, final Release5 build and native app launch verified. Full original-game frame/audio equivalence remains outside this verified claim.

Presentation follow-up: [2026-11-09 XP playback and exit](2026-11-09-battle-experience-exit.md) adds recipient HUD animation, full-rail boundary holds and a final fade without changing this reward policy.
