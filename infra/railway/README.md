# Railway API deployment

Create one Railway service from this repository. Use
`infra/railway/railway.toml` as its configuration and build from the repository
root so `services/api/Dockerfile` can package the shared `database/migrations`
directory.

Set `JDBC_DATABASE_URL`, `JDBC_DATABASE_USERNAME`, and
`JDBC_DATABASE_PASSWORD` as Railway service variables. Railway supplies `PORT`;
the application uses it without committing a port or credentials. Probe
`/actuator/health/readiness` and keep DMG files and static landing assets out
of this service.

For GitHub account login, also set `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET`,
and `GITHUB_CALLBACK_URL` to the registered GitHub OAuth App values. The callback
must point to `https://<api-host>/v1/auth/github/callback`. Configure the same
API host as `PokeAIldayAPIBaseURL` in macOS release builds.

Set `BATTLE_SEED_ENCRYPTION_KEY` to a separately generated Base64-encoded
256-bit random key in the deployment secret store. There is no production default.
Never use the public deterministic test vector from the test profile, and do not
activate the `test` Spring profile in a deployed service. Check only whether the
secret is configured; never paste its value into issues, build logs or screenshots.
Changing an existing key requires a migration plan for encrypted battle seeds.

For Google sign-in, register a Web application OAuth client with the exact
redirect URI `https://<api-host>/v1/auth/google/callback`. Set
`GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` and `GOOGLE_CALLBACK_URL` on the API
only. Each provider can be configured independently. V21 and V22 change
account columns. Stop older API instances before migrating a shared database.
V22 preserves game account IDs and moves provider identities to login_identities.
Both providers reuse their registered callback URLs for explicit linking.

V23 records login provenance and invalidates pending links on unlink.
Stop older writers before enabling unlink. Existing sessions without a
recorded origin are revoked on successful unlink for that account.
