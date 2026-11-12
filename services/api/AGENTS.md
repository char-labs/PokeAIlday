# API Agent Guide

Applies to `services/api/**`. Inherit the root `AGENTS.md`; read the relevant current architecture/domain contract first. These rules apply to the preserved server implementation and future approved API work.

- Keep core state changes and command receipts in one synchronous transaction. Use immutable public module events plus persistent Spring Modulith publication tracking for independent after-commit work. `@ApplicationModuleListener` consumers must be idempotent and version-aware; configure bounded execution/retry and test rollback, failures, duplicate/reversed delivery. Never put JPA entities, credentials, raw save JSON or CLI logs in persistent event payloads.

- Keep each top-level Kotlin class, data class, enum, or interface in its own matching named file. Do not bundle DTOs or repository interfaces into Controller, Service, Entity, or other component files. Nested types owned by a sealed hierarchy may remain nested.
- Organize HTTP adapters under each module's `api/controller`, inbound DTOs under `api/request`, and outbound DTOs under `api/response`. Keep application services, domain models, configuration, and persistence adapters in their corresponding responsibility packages rather than mixing them into HTTP packages.
- Controllers and filters handle HTTP/security adaptation; application services orchestrate use cases and transaction boundaries. Keep SQL and `JdbcTemplate`, `DSLContext`, `EntityManager`, and `DataSource` dependencies in infrastructure persistence adapters, accessed through repository contracts.
- Implement new SQL persistence adapters with the injected Spring-managed jOOQ `DSLContext` and typed DSL expressions. Do not add `JdbcTemplate` adapters or hide handwritten SQL in `dsl.fetch/execute` when equivalent DSL exists. Preserve atomic `RETURNING`, upsert, ownership/expiry predicates and service transaction boundaries. Do not claim schema-generated type safety for manually declared fields.
- Reuse module-owned typed table/field definitions and focused projection helpers across jOOQ adapters. Use typed JSONB/time mappings, bound parameters, and DSL locking/batch APIs. Preserve JPA-owned audit/version/soft-delete lifecycle where the approved design retains JPA writes; avoid cross-module generic CRUD abstractions.

- Bind external configuration to immutable, prefix-scoped `@ConfigurationProperties` data classes and inject those classes. Do not use field/constructor `@Value` injection. Preserve configuration keys, defaults, and validation when refactoring; redact secrets in properties `toString()` methods. Register properties through `@ConfigurationPropertiesScan`.

- Use explicit imports in Kotlin and Java. Wildcard imports such as `import com.pokeailday.catalog.api.*` and Java static wildcard imports are forbidden. Import each referenced type/member by name; do not let IDE auto-import settings collapse imports into `*`.
- The pre-commit hook checks staged Kotlin/Java files for wildcard imports and rejects them without rewriting files.
- Run `make api-lint` for Kotlin style checks before handing off API changes. Do not run `ktlintFormat` or bulk formatting on another session's in-progress files; formatting requires ownership of the affected files.

- Declare Spring Modulith metadata beside Kotlin types using one `@PackageInfo` marker per module/interface package. Keep modules CLOSED and expose only explicit named contracts. Do not duplicate Java package-info and Kotlin package metadata, suppress boundary checks, or open modules to make tests pass. Module-local tests obey the same boundaries; cross-module integration/architecture tests belong under `com.pokeaildaytests` with an explicit SpringBootTest application class when needed.

- Defer normal JPA writes to transaction commit. Do not add explicit `flush`, `saveAndFlush`, or `saveAllAndFlush` merely to build a response or read pending writes through jOOQ. Prepare response timestamps before saving and test visibility across committed transactions. Preserve transaction-scoped locks and idempotency constraints.
