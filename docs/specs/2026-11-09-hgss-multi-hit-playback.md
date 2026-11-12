# HGSS per-hit local battle playback

Status: Implemented; domain/runtime verified and native UI sampled. Full original pixel/timing parity remains open. User requested continuation of the demonstrated multi-hit correction and native verification. This implements the existing approved original-animation requirement.

Each successful hit of fixed-two and variable multi-hit moves calculates its own critical/damage roll and records immutable before/after Pokémon state. Accuracy is checked once for these move families. PP, move announcement and turn bookkeeping occur once. Stop when either Pokémon faints or contact puts the attacker to sleep between hits. Substitute absorbs only the hit that breaks it; later hits can reach the real target. Existing applicable after-hit/contact/item effects execute per hit, and move-finish effects execute once.

The main dialogue page owns ordered hit playback steps; it remains one user advance. Presentation consumes those steps without recalculating damage, PP or RNG. Hit steps retain before/after HP and substitute visibility and never recursively contain hits. Single-hit, miss, immunity, charge and called-move behavior remain compatible. No persisted save/API migration, telemetry or external data is introduced.

Acceptance: two/five-hit sequence, variable count, HP continuity, KO truncation, substitute break, contact recoil truncation, both actor sides, PP once, miss/immunity zero hit steps; targeted and broad domain checks; native app rendering/command flow. Original per-plane/particle pixel parity remains a separate open criterion. Triple Kick has distinct accuracy rules and must not be silently treated as the fixed-two/variable families.

Plan: [implementation checklist](../archive/plans/2026-11-09-hgss-multi-hit-playback.md). Evidence baseline: [original outcome comparison](../qa/2026-11-09-hgss-combat-outcome-reference.md). Current knowledge impact: local single-player and HGSS moves docs.

Implementation uses ordered `LocalBattleStep.hitSteps` children on one dialogue page. This is an in-memory presentation receipt only. Endure at1HP still records every successful hit, even when its HP delta is zero. Existing local combat support for abilities/items is retained; this correction does not introduce previously unsupported abilities or certify every held-item rule. The original particle wait estimator and per-plane display phase remain outside this per-hit receipt correction.
