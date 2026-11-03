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
