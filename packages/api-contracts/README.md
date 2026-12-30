# API contracts

`openapi.yaml` is the source of truth for public HTTP API contracts, including
GitHub and Google device login and account game-save synchronization. Keep it backwards
compatible within a released major API version and validate it with
`pnpm contract:lint` before merging. OAuth secrets are server-only; clients
exchange a one-time callback code and never receive provider tokens.

For a second provider, call the authenticated link/start and link/confirm
endpoints with the same recently signed-in session. Only confirm a link
initiated by the user. Never send a linkCode to session/exchange.
An ordinary login with an unlinked identity creates a separate account.

Use DELETE /v1/auth/providers/{provider} after recent sign-in to unlink one
method. A 409 preserves the last login. A 204 may invalidate the current
session. To restore a removed login, link it from the remaining account
before signing in with that identity again.
