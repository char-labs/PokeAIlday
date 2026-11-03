# Battle Foundation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpowers:executing-plans` to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the first server-owned NPC battle slice with versioned rulesets, deterministic turns, JPA command persistence, and jOOQ read projections.

**Architecture:** The Battle Core remains pure Kotlin and receives a ruleset plus deterministic roll source. The application layer owns transaction boundaries and command idempotency. JPA persistence writes aggregates and applies changes to managed entities; jOOQ reads battle summaries and ordered events without exposing JPA entities.

**Tech Stack:** Kotlin/JVM 25, Spring Boot 4.1, Spring Modulith 2.1, Spring Data JPA, jOOQ, PostgreSQL, Flyway, Testcontainers, OpenAPI.

**Spec:** `../specs/2026-11-03-server-ddd-event-storming-design.md`

## Global Constraints

- Keep one Spring Modulith deployment and use only `battle :: api` as a public Battle interface.
- Never store prompts, responses, source code, or raw CLI logs.
- Use JPA repositories for aggregate writes and managed-entity dirty checking; do not inject `EntityManager` or Hibernate `Session` into adapters.
- Use `DSLContext` only for read projections; do not use jOOQ for aggregate writes.
- Every externally submitted command has `commandId` and `expectedStateVersion`; repeated command IDs return the original result.
- Each battle stores ruleset version, RNG algorithm version, seed commit, monotonic event sequence, and a seed reveal only after completion.
- Use PostgreSQL through Flyway migrations and Testcontainers tests.

## Review Focus

- A duplicate battle action must return its original result without increasing event sequence or applying damage twice.
- A stale action must not mutate a Battle even if its action would otherwise be valid.
- A completed battle must not reveal its seed before the terminal transition commits.
- jOOQ read projections must return events in sequence order after a supplied cursor.
- A JPA dirty-checked update and jOOQ query in the same transaction must roll back together on failure.

---

### Task 1: JPA and battle schema foundation

**Files:**
- Modify: `services/api/build.gradle.kts`
- Create: `database/migrations/V2__battle_foundation.sql`
- Create: `services/api/src/test/kotlin/com/pokeailday/battle/BattleSchemaMigrationTests.kt`
- Modify: `services/api/src/test/kotlin/com/pokeailday/platform/FlywayMigrationTests.kt`

**Interfaces:**
- Produces PostgreSQL tables `rulesets`, `battles`, `battle_events`, and `battle_command_receipts` with foreign keys, unique command receipt key, event sequence uniqueness, and `version` for optimistic locking.

- [ ] **Step 1: Write failing migration test**

Assert that Flyway creates all four tables and that `battle_events(battle_id, sequence)` rejects duplicates.

- [ ] **Step 2: Run the migration test to verify it fails**

Run: `services/api/gradlew -p services/api test --tests com.pokeailday.battle.BattleSchemaMigrationTests`

Expected: FAIL because the battle schema does not exist.

- [ ] **Step 3: Add JPA dependencies and the V2 Flyway migration**

Add Spring Data JPA and Kotlin JPA support. Create UUID-keyed battle tables with a JSONB state snapshot, append-only event payload, and no token/log content.

- [ ] **Step 4: Run the migration test to verify it passes**

Run: `services/api/gradlew -p services/api test --tests com.pokeailday.battle.BattleSchemaMigrationTests`

Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add services/api/build.gradle.kts database/migrations/V2__battle_foundation.sql services/api/src/test/kotlin/com/pokeailday/battle
git commit -m "feat: add battle persistence schema"
```

### Task 2: Pure Kotlin Battle Core

**Files:**
- Create: `services/api/src/main/kotlin/com/pokeailday/battle/domain/Battle.kt`
- Create: `services/api/src/main/kotlin/com/pokeailday/battle/domain/BattleRules.kt`
- Create: `services/api/src/main/kotlin/com/pokeailday/battle/domain/BattleEvent.kt`
- Create: `services/api/src/main/kotlin/com/pokeailday/battle/domain/BattleSeed.kt`
- Create: `services/api/src/test/kotlin/com/pokeailday/battle/domain/BattleTest.kt`

**Interfaces:**
- Produces `Battle.start(...)`, `Battle.submit(action: BattleAction, commandId: UUID, expectedVersion: Long)`, and a serializable `BattleSnapshot`.
- Consumes a versioned `BattleRules` and deterministic `BattleSeed` supplied by the application layer.

- [ ] **Step 1: Write failing domain tests**

Cover a deterministic turn result, duplicate command result reuse, stale state rejection, and seed reveal only after a terminal event.

- [ ] **Step 2: Run the domain tests to verify they fail**

Run: `services/api/gradlew -p services/api test --tests com.pokeailday.battle.domain.BattleTest`

Expected: FAIL because the Battle Core does not exist.

- [ ] **Step 3: Implement the smallest Battle Core**

Implement only a two-combatant NPC battle with one `STRIKE` action, fixed damage resolved through purpose-keyed deterministic rolls, turn ownership, terminal state, and immutable events. Keep game-data specifics behind `BattleRules`.

- [ ] **Step 4: Run the domain tests to verify they pass**

Run: `services/api/gradlew -p services/api test --tests com.pokeailday.battle.domain.BattleTest`

Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add services/api/src/main/kotlin/com/pokeailday/battle/domain services/api/src/test/kotlin/com/pokeailday/battle/domain
git commit -m "feat: add deterministic battle core"
```

### Task 3: Ruleset catalog and JPA command adapter

**Files:**
- Create: `services/api/src/main/kotlin/com/pokeailday/catalog/api/BattleRulesetCatalog.kt`
- Create: `services/api/src/main/kotlin/com/pokeailday/catalog/infrastructure/persistence/query/JooqBattleRulesetCatalog.kt`
- Create: `services/api/src/main/kotlin/com/pokeailday/battle/domain/BattleRepository.kt`
- Create: `services/api/src/main/kotlin/com/pokeailday/battle/infrastructure/persistence/command/BattleEntity.kt`
- Create: `services/api/src/main/kotlin/com/pokeailday/battle/infrastructure/persistence/command/BattleJpaRepository.kt`
- Create: `services/api/src/main/kotlin/com/pokeailday/battle/infrastructure/persistence/command/BattlePersistenceAdapter.kt`
- Create: `services/api/src/test/kotlin/com/pokeailday/battle/infrastructure/persistence/command/BattlePersistenceAdapterIntegrationTest.kt`

**Interfaces:**
- Produces `BattleRepository.save(battle: Battle): Battle` and `BattleRulesetCatalog.get(version: String): BattleRules`.
- Hydrating a mutable Battle for a command, including persisted command receipts, is deferred to Task 4 where the command use case and event-cursor query are introduced together.
- Produces `BattleRulesetCatalog.get(version: String): BattleRules`.

- [ ] **Step 1: Write failing adapter integration tests**

Use a real PostgreSQL container to verify new battles are saved through `JpaRepository.save`, existing battles are changed by `entity.apply`, optimistic version conflicts are surfaced, and the adapter has no `EntityManager` dependency.

- [ ] **Step 2: Run the adapter tests to verify they fail**

Run: `services/api/gradlew -p services/api test --tests com.pokeailday.battle.infrastructure.persistence.command.BattlePersistenceAdapterIntegrationTest`

Expected: FAIL because the persistence adapter does not exist.

- [ ] **Step 3: Implement the catalog and command adapter**

Seed a minimal `npc-v1` ruleset through Flyway. Use `DSLContext` to read its JSON ruleset. For a new Battle call `save`; for an existing Battle retrieve the managed entity through `BattleJpaRepository`, call `apply`, and rely on dirty checking inside the caller transaction.

- [ ] **Step 4: Run the adapter tests to verify they pass**

Run: `services/api/gradlew -p services/api test --tests com.pokeailday.battle.infrastructure.persistence.command.BattlePersistenceAdapterIntegrationTest`

Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add services/api/src/main/kotlin/com/pokeailday/catalog services/api/src/main/kotlin/com/pokeailday/battle/infrastructure services/api/src/test/kotlin/com/pokeailday/battle/infrastructure database/migrations
git commit -m "feat: persist battles with JPA commands"
```

### Task 4: Battle use cases, jOOQ query adapter, and HTTP contract

**Files:**
- Modify: `packages/api-contracts/openapi.yaml`
- Create: `services/api/src/main/kotlin/com/pokeailday/battle/api/BattleCommandApi.kt`
- Modify: `services/api/src/main/kotlin/com/pokeailday/battle/api/BattleQueryService.kt`
- Create: `services/api/src/main/kotlin/com/pokeailday/battle/application/BattleCommandService.kt`
- Create: `services/api/src/main/kotlin/com/pokeailday/battle/infrastructure/persistence/query/JooqBattleQueryAdapter.kt`
- Create: `services/api/src/main/kotlin/com/pokeailday/battle/infrastructure/http/BattleController.kt`
- Create: `services/api/src/test/kotlin/com/pokeailday/battle/application/BattleCommandServiceIntegrationTest.kt`
- Create: `services/api/src/test/kotlin/com/pokeailday/battle/infrastructure/http/BattleControllerIntegrationTest.kt`

**Interfaces:**
- Produces `POST /v1/battles/npc`, `POST /v1/battles/{battleId}/actions`, and `GET /v1/battles/{battleId}/events?after=`.
- `BattleQueryService` returns projections, never entities or aggregate internals.

- [ ] **Step 1: Write failing use case and controller tests**

Assert battle creation returns a seed commit, an action accepts the expected version, a duplicate command returns the original events, stale version returns `409 STALE_BATTLE_VERSION`, and jOOQ returns events after the cursor in ascending sequence.

- [ ] **Step 2: Run the targeted tests to verify they fail**

Run: `services/api/gradlew -p services/api test --tests com.pokeailday.battle.application.BattleCommandServiceIntegrationTest --tests com.pokeailday.battle.infrastructure.http.BattleControllerIntegrationTest`

Expected: FAIL because use cases and HTTP adapters do not exist.

- [ ] **Step 3: Implement application, query, and HTTP adapters**

Use `@Transactional` for command methods. Keep the controller an adapter that maps errors to the documented HTTP contract. Use `DSLContext` with explicit table/field mappings for summary and ordered event projections. Do not expose JPA entities.

- [ ] **Step 4: Run targeted tests and contract lint**

Run: `./services/api/gradlew -p services/api test --tests com.pokeailday.battle.application.BattleCommandServiceIntegrationTest --tests com.pokeailday.battle.infrastructure.http.BattleControllerIntegrationTest && pnpm contract:lint`

Expected: both commands PASS.

- [ ] **Step 5: Commit**

```bash
git add services/api packages/api-contracts/openapi.yaml
git commit -m "feat: expose NPC battle commands"
```

### Task 5: Modulith boundary and full server verification

**Files:**
- Modify: `services/api/src/main/java/com/pokeailday/battle/package-info.java`
- Create: `services/api/src/main/java/com/pokeailday/catalog/package-info.java`
- Create: `services/api/src/main/java/com/pokeailday/catalog/api/package-info.java`
- Modify: `services/api/src/test/kotlin/com/pokeailday/ModulithArchitectureTests.kt`
- Modify: `docs/architecture/modulith.md`
- Modify: `docs/domain/battle/README.md`

**Interfaces:**
- Catalog exposes only its `api` named interface.
- Battle depends only on `catalog :: api`; other modules may use `battle :: api`.

- [ ] **Step 1: Write failing Modulith architecture test**

Assert the catalog and battle module relationship is valid and no internal persistence package is exposed.

- [ ] **Step 2: Run the architecture test to verify it fails**

Run: `./services/api/gradlew -p services/api test --tests com.pokeailday.ModulithArchitectureTests`

Expected: FAIL until module metadata declares the new boundary.

- [ ] **Step 3: Declare module contracts and update canonical docs**

Add closed module metadata and named interfaces. Document the implemented `npc-v1` foundation as a deliberately narrow ruleset, not full HGSS behavior.

- [ ] **Step 4: Run complete server and contract verification**

Run: `make api-test && make contract-lint && git diff --check`

Expected: all commands PASS.

- [ ] **Step 5: Commit**

```bash
git add services/api docs/architecture/modulith.md docs/domain/battle/README.md
git commit -m "test: verify battle module boundaries"
```

## Self-review

- The plan covers schema, pure domain behavior, command persistence, query persistence, HTTP contract, module boundary, and canonical documentation.
- The only shared interfaces are `BattleRulesetCatalog`, `BattleRepository`, and Battle `api`; each consuming task names the producing task.
- The plan does not claim complete HGSS battle behavior. `npc-v1` is a narrow, independently testable foundation.
- The implementation must add a regression test for each Review Focus item in Tasks 3-5.
