# Server wild Pokémon and ball shop

## Approved intent

Server-generated wild Pokémon have six independent IVs bounded by 0...31,
zero initial EVs and a uniformly selected nature. Generation IV species base
stats and capture rates cover all 151 Kanto species. Store those inputs and
their ruleset version with the encounter; capture never rerolls the instance.

## Party median scaling (2026-11-04)

`hgss-wild-v2` derives level from the median level of the entire owned party,
including fainted Pokémon. Each IV uses the median of that same IV among party
members with stored IVs. Pending captures are not party members. For even sample
sizes use the arithmetic mean of the middle pair, rounded down.

The initial data policy samples levels uniformly within median ±2 (2...100),
and each IV uniformly within its median ±5 (0...31). Intersect bounds before
sampling to avoid concentrating probability at the edges. Unknown legacy IVs
are excluded from IV medians; when none are known use uniform 0...31 without
modifying the legacy members. Levels always include legacy members.

Offsets and allowed levels are published as `encounterScaling` in the versioned
DB ruleset. V1 encounters retain their original generation policy and identity.
The server calculates the party snapshot inside the command transaction; clients
cannot send replacement median values. Species weighting and nature selection
remain separate from the party median policy.

Published catalog versions live in PostgreSQL rulesets. An active-version
pointer can change without rebuilding the app. Published versions are immutable;
new encounters use the active version, existing encounters keep their version.
The initial shop sells Poké, Great and Ultra Balls with prices and badge/level
requirements from the database. Additional ball multipliers can be published as
data; conditional ball algorithms require a supported resolver version.

Server commands require authenticated ownership, expected save version and a
command UUID. Transactional receipts make retries idempotent. Inventory, wallet,
wild stats and capture outcomes move through server commands. Existing legacy
Pokémon are preserved; missing IVs are not silently rerolled on decode.

## Implementation checklist

- Import pinned PokeAPI species/stats/history/nature facts and retain provenance.
- Add versioned DB catalog, stat calculator and cryptographic random generation.
- Persist instances and idempotent commands using JpaRepository writes and jOOQ reads.
- Add encounter, purchase, battle/capture and roster resolution commands.
- Connect macOS commands and display server stats/catalog; preserve legacy decoding.
- Verify IV boundaries, formula/nature flooring, capture identity, purchases,
  stale versions, duplicate commands, capacity and module boundaries.

## Boundaries

Local token XP remains the existing transitional input; this change does not
prove token authenticity. New species selection excludes legendary/mythical
species using catalog data. Wild EVs start at zero; EV training and full HGSS
move/type/ability battle effects are separate work.
