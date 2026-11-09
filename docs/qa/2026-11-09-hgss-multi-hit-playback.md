# Multi-hit receipt correction and native verification

This continues the [original combat-outcome audit](2026-11-09-hgss-combat-outcome-reference.md) under the [approved per-hit specification](../specs/2026-11-09-hgss-multi-hit-playback.md).

## Correction

`LocalCombat` no longer multiplies one damage roll by a fixed/variable hit count. It checks accuracy and spends PP once, selects the bounded hit count, and independently resolves each hit's damage/critical and applicable existing secondary/contact effects. Move-finish/turn bookkeeping remains outside that loop. Remaining hits stop when either participant faints or contact puts the attacker to sleep, matching pinned `ov12_0224CF14`. A substitute absorbs the hit that breaks it; later hits reach the real target. Endure can produce zero-HP-delta hits, which still have separate playback records.

The original move announcement owns ordered immutable `LocalBattleStep.hitSteps` with Pokémon snapshots, before/after HP and initial substitute visibility. Children have no further hit steps. This is transient presentation data, not a save-schema/API migration. `PetView` consumes the sequence on the same dialogue page, retaining input lock between hits. It never recalculates damage, RNG or PP. Existing single-hit/called-move/switch paths retain their contracts.

## Automated evidence

- Initial Double Kick regression failed with zero child hits; after the correction it records two continuous HP transitions, one announcement and one PP consumption.
- Domain coverage includes variable two-to-five hits across deterministic seeds, Skill Link five hits, early target KO, simultaneous KO, substitute break followed by body damage, both actor sides, miss/type immunity with no hit playback, contact Flame Body affecting the next hit and Endure retaining hits at1HP.
- Full final PetDomain:280 tests in53 suites passed (`/tmp/hgss-multihit-domain-complete.log`), including the added contact-sleep interruption regression. A broad run caught the self-destruct/simultaneous-KO regression while introducing the loop; its stop condition was narrowed to multi-hit families and the full suite rerun successfully.
- PetPresentation excluding the previously completed all-move smoke class:426 tests in89 suites passed (`/tmp/hgss-multihit-presentation.log`). That run preceded the final input-lock ownership adjustment; final app/runtime compilation is recorded below. The renderer/simulation itself was not changed by this correction.
- The final standalone local-combat probe records Double Kick2 hits and this seed's Bullet Seed3 hits, with PP consumed once. Miss/immunity produce no corresponding attack animation. `scripts/hgss-battle-outcome-probe.swift` now distinguishes dialogue announcements from child hit playback.

## Native evidence

A Debug app is copied to ignored `build/ux-review/multihit/MultiHitQA.app`, ad-hoc signed with bundle ID `com.pokeailday.macos.multihitqa`. Its profile is separate from canonical `PokeAIlday/local-v1`. Fixtures and screenshots are local QA artifacts; no install/distribution or canonical-save replacement occurs.

Normal app controls open the battle, select Double Kick and advance the following dialogue pages back to the command menu. The actual native image `double-second-click.json` captures the original foot/particle effect over Venusaur with the dialogue control unavailable and the wait prompt visible. After playback the dialogue control returns. The save records PP30→29 for the first command and committed target damage; advancing dialogue does not spend additional PP.

The first cold-cache capture burst and a later burst sampled only the post-animation state; these static bursts do not prove two rendered hit cycles. A direct system video capture attempt returned exit1, so no successful native video recording is claimed. Native control flow/effect/input locking and the runtime queue's exact hit sequence are separate evidence, not a frame-perfect native-video oracle.

## Remaining boundaries

The prior audit's multi-hit aggregation failure is corrected for the fixed-two/variable families. Triple Kick has separate accuracy rules and is not silently included. Previously unsupported abilities/held-item rules are not implemented by this slice. Original combat RNG/damage amounts and all multi-hit combinations are not certified equal.

Particle/graphics-plane timing remains open. Original controlled move24 spans main ticks564–603 versus the app receipt duration55; move53 spans564–699 versus app224. The VM uses a conservative emitter lifetime upper bound for waits, while real particle lifetimes are randomized. This is a concrete timing investigation lead, not a justification to globally shorten receipts or shift every layer. The prior matched-seed/lag experiment remains measurement evidence, not parity certification.

Final app/runtime validation: the queue test covers fixed2 and valid Cloyster/Skill Link5 hit contexts, save round-trip, PP once and rejection of duplicate commands (`/tmp/hgss-multihit-runtime-complete.log`:2 tests, one parameterized with2 cases). Final Debug app build passed (`/tmp/hgss-multihit-app-complete.log`). The actual native copy preceded the last contact-sleep guard; that extra condition is verified by the final280-test domain run and runtime rebuild. Native binary fingerprints are retained in the ignored evidence directory.

A native five-hit fixture uses actual Cloyster ability slot2/Skill Link, rather than a noncanonical ability on Charizard. The latter was normalized back to Blaze and was rejected as five-hit evidence. The valid fixture retains Skill Link after app normalization; PP30→29 and target HP271→266 are recorded separately. The source/runtime hit records establish five hits; sparse native screenshots are not presented as a five-cycle frame-count oracle.

Remaining verification: full original particle/per-plane timing and all-outcome pixel parity, original held-item/unsupported-ability coverage, Triple Kick's distinct accuracy behavior, and a successful continuous native video capture. No commit/push/install/distribution was performed.

The valid native Cloyster flow was advanced through its subsequent dialogue back to the command menu, confirmed by the inspected `five-command-ready.png`. `five-valid-after.json` retains Skill Link and PP29 with target HP266, so dialogue completion did not spend again. The owned QA app was stopped after evidence collection. Changed-document relative links, repository layout and `git diff --check` passed. The all-move smoke class and unaffected API/web/root multi-scheme checks were not rerun for this slice.
