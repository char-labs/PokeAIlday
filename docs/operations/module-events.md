# Persistent module events

Game saves and new game commands publish `GameSaveChanged` within the business
transaction. Spring Modulith JPA stores listener delivery records atomically.
`SaveVersionListener` runs asynchronously after commit in a new transaction and
maintains the realtime latest-version projection. The projection is internal
metadata; there is no WebSocket/client push endpoint in this pilot.

## Invariants

- Save state and command receipt stay synchronous and atomic.
- Transaction rollback must not leave deliverable publications.
- Events never contain raw save JSON, credentials or usage logs.
- Consumer projection advances only for greater versions; retries are idempotent.
- Consumers must not assume ordering or exactly-once execution.
- JPA registry infrastructure shares the existing transaction manager/data source;
  business data adapters continue to use jOOQ DSL.

## Recovery

Failed/stale delivery requires retry and observability. Keep startup-wide replay
disabled for multiple instances. Bound worker count, queue size, retry batch size,
minimum retry age and attempts. Exhausted failures need operator diagnosis; do not
delete them to hide errors. Before manual resubmission, fix the cause and verify
the consumer remains idempotent. Completed registry entries are deleted under the
configured completion policy, so this is not an event audit archive.

Event payload class/package changes require a compatibility/migration plan for
outstanding records. Long-running consumers must have a staleness interval larger
than their expected duration to avoid unnecessary redelivery. Database projection
updates use compare-by-version upserts and remain safe when duplicates occur.

Each new business mutation constructs a fresh event instance and event ID. Do not
publish the same event object concurrently as multiple source publications:
Modulith 2.1.1 tracks in-progress publication by object identity and listener ID.
Redeliver failed work through the registry recovery API instead. Duplicate effects
are independently guarded by the projection's monotonic version comparison.

The executor has four virtual-thread workers and a bounded 256-task queue. A multi-device load
test exposed excessive rejection with the former four-task executor without a queue.
Overflow still rejects immediately and relies on durable registry recovery. Caller-runs
and blocking submission are avoided because after-commit callers can still hold DB resources.
Published/resubmitted records become stale after five minutes;
processing records after ten minutes. Staleness checks run every minute. Failed
delivery retries run every 60 seconds with minimum age 30 seconds, batch/in-flight
limit 20 and maximum five attempts. Tune staleness and capacity together; this is
eventual convergence, not an immediate notification SLA.

## Verification

Run `make api-test` for smoke, PostgreSQL concurrency and consistency regressions,
then `make api-lint`. Tests must wait for observable consumer completion with
timeouts, not assume the projection exists when the producer returns.
