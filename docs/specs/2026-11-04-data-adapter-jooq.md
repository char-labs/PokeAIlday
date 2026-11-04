# Reusable jOOQ data adapters

Status: Approved by user request

## Intent and scope

Refactor all existing jOOQ-backed data adapters to typed DSL expressions,
module-owned table/field definitions, and reusable projection/read helpers.
Remove plain SQL execution and repeated ad-hoc field construction. Preserve
HTTP/domain contracts and published catalog caching, locking and idempotency.

Existing JPA aggregate writes remain: JPA owns entity auditing, soft delete and
optimistic versions. Replacing this lifecycle with jOOQ writes is a different
persistence design change, not required to fully express current jOOQ operations
through its DSL. Manually typed schema definitions are not schema-generated code;
integration tests remain necessary to detect schema drift.

## Boundaries

- Catalog: share publication-pointer and immutable definition reads internally,
  preserving category predicates and existing cache semantics.
- Gamesync: typed JSONB/Instant projections, optional FOR UPDATE, transaction-level
  advisory locking for first saves, command receipt reads; retain JPA writes.
- Battle: reusable typed tables/fields for event/receipt batches and owner-scoped
  joined projections; preserve order, soft-delete filters and current inner join.
- Identity: retain the prior complete DSL implementation and regression tests.
- Do not create a cross-module generic CRUD framework or expose schema internals.

## Official references

- [FOR UPDATE](https://www.jooq.org/doc/latest/manual/sql-building/sql-statements/select-statement/for-update-clause/)
- [Batch execution](https://www.jooq.org/doc/latest/manual/sql-execution/batch-execution/)
- [SQL building manual](https://www.jooq.org/doc/latest/manual/sql-building/)

## Acceptance and verification

Compile all production/test code. Run PostgreSQL adapter and existing API
integration/regression tests. Run read-only API lint and inspect changed files.
Check no plain SQL execution remains in production adapters. Do not run a broad
automatic formatter or change migration data to make tests pass.

## Verification evidence

The full API test suite passed (55 tests), including real PostgreSQL adapter
coverage for catalog documents, game saves/receipts, identity and battle. A newly
added save test exposed an existing JPA merge audit timestamp issue: save now reads
the managed entity returned by saveAndFlush, preserving the generated timestamp.
Plain SQL execution guards and module architecture checks passed. Formatting of
new/changed adapter files was corrected manually without a broad formatter.
