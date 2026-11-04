# HGSS learnsets, types and stat stages

The user requested research and implementation of Pokémon-specific level-up moves, 2×/4× effectiveness and techniques that raise/lower user or opponent stats. All battle decisions and learning validation belong to the server. This extends the battle animation spec without turning visual profiles into rules.

## Data and versioning

Import the 151 Kanto species' HGSS level-up learnsets from pinned PokeAPI CSV data (`e5b79b2e15d7c50735a945936afd4cd1cfd94eae`, version group 10, learn method 1). Restore pre-change move fields, pre-Fairy species typing and Gen IV Steel resistances from historical tables. The catalog contains 2,008 species/level/move entries and 370 distinct learnset moves, plus Struggle. Preserve ordering of simultaneous-level entries. No runtime dependency on PokéAPI.

PokeAPI's move stat-change metadata is current, so reviewed Gen IV overrides must be stored as explicit reference data (Growth, String Shot, Minimize, Sweet Scent and Tail Glow), not hidden in combat code. Publish an immutable `battle-policy` ruleset through a separate active pointer. Pin each battle to its version. A handler/support manifest declares executable effect families. Moves needing unimplemented weather, items, abilities, switching, delayed/reflected damage or multi-turn state must be explicitly unavailable, not silently treated as normal damage. The full learnset remains available for learning and future support.

## Learning

Default, following the HGSS reproduction brief and the recommendation sent to the user: maximum four known moves; when full, queue a choice to forget a selected slot or decline the new move. A multi-level gain queues each eligible move in level/order sequence. The server validates ownership, the first pending move ID and selected slot, consumes only that choice, and cannot modify an ongoing battle's moves. Declined/previously processed moves are not reoffered by retries. Persist pending choices and learning checkpoints in each Pokémon. Wild Pokémon start with the newest four moves available at their level. Legacy saves are adopted once; existing valid move PP is preserved when catalog identities match.

Existing XP/progression acceptance is not replaced with a new token-proof system in this scope. Learning is reconciled through a server command after accepted progression changes; the client must stop appending invented 40-power/20-PP moves for server-managed saves. Server write validation protects known move data and learning queues.

## Combat core

- Damage class chooses Attack/Defense or Special Attack/Special Defense from the move, not from its type. Apply Gen IV STAB, integer floors, random 85–100%, criticals, burn and ordered dual-type multipliers. Include 0×, ¼×, ½×, 1×, 2×, 4×. No Fairy typing.
- Keep battle-only stat stages for Attack, Defense, Special Attack, Special Defense, Speed, Accuracy and Evasion, clamped to −6…+6. Normal stats use `(2+n)/2` or `2/(2−n)`; accuracy/evasion use thirds. Reset at battle boundaries. Effects may target the user or opponent, have guaranteed/probabilistic changes and must report the actual clamped change.
- Resolve attacks by priority, then staged Speed; ties use server randomness. A fainted Pokémon cannot execute the second attack. Consume PP only when an action executes. Validate every selected move against server-owned slots and the pinned catalog; ignore client-supplied power/type/effect metadata.
- Preserve existing medicine/capture turn policy. Move effects, hits, misses, immunity, type effectiveness, criticals and stage changes become ordered receipt presentation events. Clients only display them.

## References

- https://pokeapi.co/docs/v2 (move past values, damage class, stat changes, learnset version groups)
- https://github.com/PokeAPI/pokeapi/tree/e5b79b2e15d7c50735a945936afd4cd1cfd94eae/data/v2/csv
- https://github.com/pret/pokeheartgold/tree/master/files/battledata/script (original battle/effect sequencing)

Verify representative level-up lists, Gen IV Tackle values, pre-Fairy Clefairy, dual-type 4×/¼×/immunity, STAB/class/stages, priority, bounds and secondary-effect probabilities; integration tests must prove server persistence, choice idempotency and resistance to client move forgery.
