# Typed game state

User-authorized replacement of JsonNode-based game processing. Preserve the HTTP JSON shape, schema version 1, JSONB storage, Swift inventory representation, receipt atomicity, locks, server ownership and existing rules. This is not a database normalization or new gameplay-policy release.

Introduce explicit Kotlin snapshot types for game, Pokémon, progression, move, learning, inventory, encounter and battle. HTTP state and presentation fields use those types. Application services and recovery/learning/turn rules access typed properties, not Jackson nodes or string-path wrappers. Unknown fields remain opaque compatibility data and are not used to authorize commands. Preserve them on save/command round-trips. Invalid modeled structures must fail rather than silently become zero-valued data.

Keep JSON codecs and the legacy alternating-array/object inventory conversion at serialization boundaries. Copy typed snapshots before mutation so pre-turn presentation and idempotent receipts remain stable. Keep JPA writes at transaction commit and jOOQ reads/locks in persistence adapters. Update existing integration fixtures to explicitly decode/encode snapshots when testing wire compatibility; do not reintroduce `.path` into production types.

Verify old fixtures, unknown-field round trips, inventory shapes, malformed values, save ownership protection, recovery, learning, battle, command retries and concurrent writes. Run API lint/tests, OpenAPI lint and repository checks. Keep concurrent macOS/architecture changes intact and isolate test output from other sessions.
