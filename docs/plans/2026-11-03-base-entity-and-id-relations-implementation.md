# BaseEntity and ID-only Persistence Implementation Plan

> Status: In progress
> Spec: `../specs/2026-11-03-base-entity-and-id-relations-design.md`

## Tasks

- [x] Add shared JPA `BaseEntity` with VM timestamps and Hibernate timestamp soft delete.
- [x] Remove JPA associations from battle event and command receipt persistence; store `battleId` directly.
- [x] Keep aggregate state writes in JPA and use `DSLContext` batches for append-only events and receipts.
- [x] Consolidate current schema into one V1 baseline with no physical FK constraints and ID lookup indexes.
- [ ] Compile the API and verify persistence/migration behavior before marking the spec Verified.

## Implementation notes

- The single V1 baseline is for fresh development databases; existing databases with the previous migration history must be recreated.
- jOOQ queries must explicitly exclude `deleted_at IS NOT NULL`; Hibernate's soft-delete filter does not apply to jOOQ.
- Account deletion has no endpoint yet. Future deletion use cases must explicitly handle game saves and sessions because database cascades are removed.
