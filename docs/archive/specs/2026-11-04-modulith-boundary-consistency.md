> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/architecture/modulith.md](../../architecture/modulith.md), [services/api/AGENTS.md](../../../services/api/AGENTS.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Modulith source boundary consistency

Status: Verified
Last verified against code: 2026-11-04

## Findings

The original production-only verification passed: gamesync references catalog's
named api, battle's named api, identity's root API and platform's persistence API.
No production catalog-internal reference was found. Java package-info metadata
existed in a separate source root while almost all implementation types were Kotlin.
IDE source-model/indexing mismatch is a possible explanation for production-source
warnings, not a proven IDE defect.

An explicit ImportOption including module-scoped test classes reproduced real
boundary violations: SaveVersionEventIntegrationTest was assigned to realtime
while directly accessing gamesync HTTP/application internals and platform event
recovery internals. Multiple method/constructor references amplified the warnings.

## Resolution

- Convert all 10 module roots and four named interfaces to Kotlin @PackageInfo
  markers. Preserve CLOSED status and the exact dependency allowlists. Remove the
  Java originals rather than keeping duplicate declarations.
- Place cross-module event integration and architecture tests outside the application
  module base package, under com.pokeaildaytests. Set the integration test's
  SpringBootTest application class explicitly. Do not expose internal services,
  requests or repositories merely to let integration tests access them.
- Remove the name-based test exclusion. Verify both the default production model
  and a model explicitly including all module-scoped test classes.
- Assert the exact 10-module inventory, all CLOSED, all four named interfaces
  discoverable, and representative implementation types still non-exposed.

## Metadata contracts

| Owner | Contract | Consumers |
| --- | --- | --- |
| catalog | api | battle, gamesync |
| battle | api | gamesync, matchmaking, realtime |
| gamesync | events | realtime |
| platform | persistence | battle, gamesync |
| identity | root API | gamesync, usage |

Existing stub-module dependencies (roster -> progression -> usage -> identity)
are retained; no broad wildcard dependency or OPEN module is introduced.

## Verification and IDE handoff

Run a one-time Gradle clean after conversion so stale Java package-info.class files
cannot collide with Kotlin metadata. Run the full API tests and lint. Reload the
Gradle project in an already-open IDE after source-root changes. Runtime/model
verification is executable evidence; live IDE inspection results are not claimed
unless inspected separately. Historical implementation plans may retain their
original Java paths and are not current metadata instructions.

Official reference: [Spring Modulith 2.1.1 Kotlin metadata](https://github.com/spring-projects/spring-modulith/blob/2.1.1/src/docs/antora/modules/ROOT/pages/fundamentals.adoc).

## Verification evidence

- The explicit all-module-source model first reproduced non-exposed-type and
  disallowed-target violations in the event integration test.
- After relocation, all three architecture tests passed: production boundaries,
  module-scoped test boundaries, and closed/exposed/non-exposed contract assertions.
- Full API suite: 75 tests passed, including the relocated PostgreSQL async event
  integration tests. `make api-lint`, `make layout-check` and `git diff --check` passed.
- No OPEN-module change, suppression, broader dependency wildcard or extra public
  implementation interface was introduced. Concurrent macOS changes were preserved.
