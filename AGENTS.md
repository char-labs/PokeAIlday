# PokeAIlday Agent Guide

## Product and repository boundaries

- This is an unofficial, non-commercial macOS Pokémon fan pet and a polyglot monorepo.
- Keep token processing local. Never add prompt/response collection, telemetry, or upload of raw CLI logs without an explicit product decision.
- Preserve the boundaries documented in `docs/architecture/monorepo.md`, `docs/architecture/server-and-sync.md`, and `docs/adr/0001-server-platform.md`.
- Read the relevant product/design spec under `docs/specs/` and implementation plan under `docs/plans/` before changing behavior. Treat plans as historical when their work is complete; confirm current code and docs.
- Skills such as Superpowers may guide the workflow, but are optional tooling rather than project prerequisites. Keep durable project artifacts in tool-neutral repository paths (`docs/specs/`, `docs/plans/`, `docs/adr/`, and `docs/operations/`); never create or link project docs under a skill/plugin-named directory.
- For user-visible behavior or domain-rule changes, follow `docs/operations/sdd-pilot.md`: approve a spec before implementation, and update impacted current knowledge docs in the same change. Small maintenance can use a lighter path.
- Keep approved intent separate from observed code behavior. If they conflict, surface evidence and resolve the decision; do not silently make documentation conform to code.
- Use native tooling through existing root Make targets when available. Do not introduce a second root orchestrator.

## Classify each request

Before acting, identify the request shape and use the matching path:

| Request | Path |
| --- | --- |
| Question, diagnosis, or review | Inspect relevant evidence and report findings. Do not change files unless asked. |
| Small, clear code change | Identify affected package and acceptance criteria, make the narrow change, run the targeted check. |
| New behavior or multi-package change | Inspect current implementation and relevant docs, write/update a short design and implementation checklist, then implement in reviewable slices. |
| Visual or image work | Confirm target surface and dimensions from context, use image generation when a raster asset is requested, and inspect final output. |
| Deployment or release | Verify environment, credentials, signing, and target first. Prepare and validate the deliverable; request user approval before publishing or deploying unless already explicitly authorized. |

If requirements materially affect architecture, privacy, data migration, or public product claims, surface the decision before implementing. For routine details, choose the least surprising option consistent with existing conventions and record the choice.

## Agent and hook policy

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

- Use one primary agent by default. Delegate only when the user asks for agents/parallel work or when independent tasks can be safely separated; define file ownership and integrate/review results yourself.
- Keep delegated tasks bounded, with their own acceptance criteria and no overlapping edits where possible.
- Hooks are fast guardrails, not substitutes for review or CI. Run only the hook relevant to changed files and the requested scope.
- Never allow a hook to rewrite or discard user changes. Do not run destructive cleanup commands.
- Do not commit, push, publish, or deploy unless the user explicitly asks. A request to push authorizes the necessary commit and push for the requested work.

## Verification and handoff

- Declare Spring Modulith metadata beside Kotlin types using one `@PackageInfo` marker per module/interface package. Keep modules CLOSED and expose only explicit named contracts. Do not duplicate Java package-info and Kotlin package metadata, suppress boundary checks, or open modules to make tests pass. Module-local tests obey the same boundaries; cross-module integration/architecture tests belong under `com.pokeaildaytests` with an explicit SpringBootTest application class when needed.

- Defer normal JPA writes to transaction commit. Do not add explicit `flush`, `saveAndFlush`, or `saveAllAndFlush` merely to build a response or read pending writes through jOOQ. Prepare response timestamps before saving and test visibility across committed transactions. Preserve transaction-scoped locks and idempotency constraints.

- Do not claim checks passed unless they were run and passed. Report skipped checks and environmental blockers explicitly.
- Prefer targeted checks first; use `make check` for broad non-macOS validation and `make macos-test` for macOS changes when the required tools are available.
- Before marking a feature spec verified, check acceptance-criteria evidence, documentation impact, and internal links; update or supersede specs when later behavior changes.
- Review `git diff` and `git diff --check` before handoff. Keep commits focused and describe the result, checks, and remaining risks.
- For deployment, preserve the documented unsigned/unnotarized DMG boundary; never imply it is publicly distributable until signed and notarized.
