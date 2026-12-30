# API contracts

`openapi.yaml` is the source of truth for public HTTP API contracts, including
GitHub and Google device login and account game-save synchronization. Keep it backwards
compatible within a released major API version and validate it with
`pnpm contract:lint` before merging. OAuth secrets are server-only; clients
exchange a one-time callback code and never receive provider tokens.
