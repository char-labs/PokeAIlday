# Identity persistence with jOOQ DSL

Status: Approved by user request

## Scope

Replace the identity JDBC adapter with a Spring-injected `DSLContext` adapter.
Preserve the repository contract, HTTP responses, token hashing, expiry and
ownership predicates, and application-service transactions. No schema migration
or authentication-policy change is required.

Use typed fields and identifier-safe `DSL.name`/`DSL.table` expressions rather
than SQL strings. This project does not currently configure jOOQ schema code
generation: manually typed fields provide expression/value typing but cannot
detect database column renames at compilation time.

## Required semantics

- Login-code consumption: one UPDATE with expiry/unconsumed predicates and RETURNING.
- OAuth-state consumption: one DELETE with expiry predicate and RETURNING.
- Session rotation: revoke the matching token and create its replacement inside
  the existing service transaction.
- GitHub account upsert: ON CONFLICT on GitHub user ID, returning the stable user ID.
- Device list: DISTINCT ON device ID, latest last-seen record first, active sessions only.
- Time values: preserve PostgreSQL timestamp-with-time-zone/Instant semantics and DB current time.

## Official references

- [UPDATE RETURNING](https://www.jooq.org/doc/latest/manual/sql-building/sql-statements/update-statement/update-returning/)
- [ON CONFLICT](https://www.jooq.org/doc/latest/manual/sql-building/sql-statements/insert-statement/insert-on-conflict/)
- [DISTINCT ON](https://www.jooq.org/doc/latest/manual/sql-building/sql-statements/select-statement/select-clause/select-clause-distinct-on/)

## Verification

Compile production/test code, run identity service and architecture regressions,
and exercise the adapter against PostgreSQL. Run read-only API lint and report
style failures without modifying unrelated work. No live GitHub calls are needed.

## Observed verification

Production compilation and 13 focused tests passed, including four PostgreSQL
repository integration tests, four session service tests, four source architecture
checks and one Modulith boundary check. `make api-lint` passed after formatting.
The temporary formatting filter did not constrain changes as intended and API-wide
formatting occurred; this is recorded as an execution deviation, not an intentional
expansion of repository behavior. Existing uncommitted work was not reset.
