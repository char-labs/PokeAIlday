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
