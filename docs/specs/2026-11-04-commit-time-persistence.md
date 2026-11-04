# Commit-time persistence and concurrency

Status: Approved by user request

Remove explicit saveAndFlush calls from game-save and command-receipt writes.
Do not suppress normal JPA commit-time synchronization or discard pending writes.
Services retain Spring transaction boundaries and transaction-scoped owner locks.

Save responses must carry the same updatedAt that is persisted after commit.
Assign a microsecond-precision timestamp before save; lifecycle auditing preserves
that timestamp and automatically timestamps other entity updates. Retain creation
auditing, soft delete and optimistic locking. Nullable new-entity version allows
Spring Data to persist new assigned-ID saves rather than unnecessarily merging.

JPA changes are not promised visible to a jOOQ query before commit. Tests should
exercise independent committed transactions rather than add test-only flushes.

Concurrency acceptance:

- Competing first saves or updates with the same expected version yield one
  success and one version conflict, not a lost update or duplicate insert.
- Replayed command IDs return one stored result without applying rewards twice.
- Concurrent exchange of one login code and refresh of one token succeed once.
- Transaction failures roll back writes and release owner advisory locks.
- Response timestamps match subsequent database reads.

Audit and run PostgreSQL concurrency tests with independent worker transactions,
bounded waits and committed fixtures. Preserve domain policy and API contracts.

## Verification evidence

Full API test suite and `make api-lint` passed. PostgreSQL concurrent tests cover
first-save/update version races, duplicate purchase idempotency, one-time login
exchange and token refresh rotation. Commit-separated persistence tests verify
exact response/database timestamps and rollback of both save and receipt writes.
These are bounded scenario tests, not a claim of exhaustive concurrency proof.
