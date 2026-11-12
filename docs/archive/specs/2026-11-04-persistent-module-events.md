> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/operations/module-events.md](../../operations/module-events.md), [services/api/AGENTS.md](../../../services/api/AGENTS.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Persistent module events pilot

Status: Verified
Last verified against code: 2026-11-04

## Decision

Use Spring Modulith 2.1.1 starter-jpa with the existing JPA transaction manager
and database. Publish immutable GameSaveChanged metadata inside successful save
and new command transactions. Replayed commands and rejected conflicts do not
publish. A realtime module ApplicationModuleListener maintains the latest saved
version metadata for each owner as a durable, eventually consistent projection.
This pilot does not implement WebSocket delivery or client subscription APIs.

The core save, money/item changes and receipt remain atomic and synchronous.
Registry entries participate in that transaction; listeners execute after commit
in independent transactions. Events contain only IDs, version and timestamp,
never save JSON, tokens, prompts or CLI logs.

## Reliability

The projection updates only when incoming version is greater than stored version.
Duplicates and reversed delivery cannot overwrite newer state. Registry-backed
delivery is retryable, not exactly-once. Configure bounded execution, stale/failed
publication recovery with capped attempts and bounded batches. Do not unconditionally
republish on restart in multi-instance deployments. Completed publication rows
are deleted; exhausted failures remain available for diagnosis/manual recovery.
Flyway owns registry and projection tables; Hibernate does not create production
schemas. Existing explicit-flush prohibition remains.

## Verification

- PostgreSQL smoke: context/migrations, event serialization, commit -> listener -> projection.
- Rollback: neither projection nor durable delivery remains.
- Consumer failure: producer commit remains, retry recovers projection.
- Duplicate and out-of-order concurrent delivery: latest version wins.
- Existing save races, duplicate commands, auth races, rollback and full API suite.
- API lint, source/module boundaries, diff review.

## References

- https://docs.spring.io/spring-modulith/reference/events.html
- https://docs.spring.io/spring-modulith/reference/appendix.html
- https://docs.spring.io/spring-framework/reference/data-access/transaction/event.html

## Verification evidence

Full API suite: 72 tests passed, including PostgreSQL startup/migrations, event
commit/rollback, failed-listener recovery through the configured recovery bean,
duplicate command publication prevention, monotonic concurrent projections and
the existing save/session concurrency regressions. `make api-lint` and
`git diff --check` passed. Testcontainers contexts close before their databases,
preventing background registry/scheduler access after container teardown.

The initial projection upsert failed because its current-row version column was
unqualified; qualification fixed the PostgreSQL ambiguity. A test also exposed
the registry's object-identity tracking: distinct source publications now use
fresh event IDs/instances, while actual redelivery uses the persisted registry.
No production endpoint, live WebSocket connection, multi-process failover or
exhaustive load/saturation benchmark is claimed by these scenario tests.
