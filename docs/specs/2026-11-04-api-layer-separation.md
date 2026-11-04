# API type and persistence separation

Status: Approved by user request

Keep HTTP contracts, configuration keys, SQL behavior and authentication policies
unchanged. Split top-level Kotlin types into individually named files. Preserve
intentional nested sealed variants and top-level utility functions.

HTTP controllers live under each module's `api/controller`, inbound models under
`api/request`, and outbound models under `api/response`. Update Kotlin imports and
Spring Modulith named interfaces where public module contracts move. HTTP routes
and JSON field names remain unchanged.

Identity controllers and the device filter delegate use cases to application
services. Services depend on repository contracts; jOOQ DSL implementations
live under identity infrastructure persistence. Session exchange/refresh retain
their atomic transaction boundaries. Existing battle/catalog/gamesync persistence
adapters remain the data access boundary.

Verification: compile production and test sources, run architecture and focused
identity behavior tests where available, run read-only API lint, review diffs.
Existing unrelated style debt is reported without mass formatting.

## Verification evidence

- Production and test Kotlin compilation passed after final package moves.
- Three source architecture checks, one Spring Modulith boundary check, and four
  device-session service regression tests passed (8 total).
- Database integration and live GitHub OAuth flows were not exercised in this
  focused run. Subsequent identity/data-adapter jOOQ work ran the full 55-test API
  suite successfully. See the identity jOOQ spec for the later formatting execution
  deviation; no baseline suppression was introduced.
