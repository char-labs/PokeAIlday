# Typed game-state migration

Spec: [typed game state](../specs/2026-11-04-typed-game-state.md).

1. Add individually named typed snapshot models and a codec for legacy JSON/Swift inventory compatibility; cover round-trip and invalid-input cases.
2. Change save/request/response/presentation/persistence boundaries to typed snapshots. Preserve unknown fields and transaction behavior.
3. Convert policy, recovery, learning and turn processing to typed properties, then migrate command orchestration without changing gameplay rules.
4. Update wire-format fixtures, OpenAPI state schemas and current architecture docs.
5. Run isolated API integration/architecture/style tests and contract/layout checks; report exact verification and limitations.

## Implemented and verified

Completed all five steps. HTTP state/presentation and persistence use explicit snapshot types; application policies, recovery, learning, command and turn processing no longer depend on Jackson trees. Unknown compatibility fields survive copies and commands; legacy inventory inputs emit the Swift representation. Receipt request comparison is semantic to preserve retries across serializer differences. Existing transaction/locking/JPA/jOOQ boundaries remain intact.

The full isolated API suite passed 83 tests with zero failures/errors/skips. OpenAPI lint passed. Kotlin lint, repository layout and whitespace checks also passed. Details and constraints: [typed state architecture](../architecture/typed-game-state.md). No production app launch or deployment was performed.
