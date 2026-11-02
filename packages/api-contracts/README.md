# API contracts

`openapi.yaml` is the source of truth for public HTTP API contracts. Keep it
backwards compatible within a released major API version and validate it with
`pnpm contract:lint` before merging.
