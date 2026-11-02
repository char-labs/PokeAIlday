# Monorepo and Server Foundation Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Convert the current Swift/Tuist-only repository into a monorepo and add a locally runnable, Railway-ready Kotlin/JVM 25 Spring Modulith API foundation without changing existing app behavior.

**Architecture:** Move the complete Tuist workspace beneath `apps/macos` while preserving its internal project-relative references. Add independently buildable `apps/web`, `services/api`, `packages/api-contracts`, `database/migrations`, and `infra/railway` boundaries. The first API is a single deployable Spring Boot MVC application with virtual threads, PostgreSQL/Flyway connectivity, Spring Modulith structural verification, and no user-facing domain behavior.

**Tech Stack:** Swift/Tuist, pnpm workspace, Next.js static app shell, Kotlin 2.4.21 targeting JVM 25, JDK 25, Spring Boot 4.1.2, Spring Modulith 2.1.1, Spring MVC, Spring Boot Actuator, jOOQ, Flyway, PostgreSQL 18, Testcontainers, Docker Compose, Railway.

**Spec:** `docs/superpowers/specs/2026-11-02-monorepo-kotlin-server-design.md`, `docs/architecture/monorepo.md`, `docs/architecture/modulith.md`, and `docs/adr/0001-server-platform.md`.

## Global Constraints

- Keep the existing macOS behavior, Tuist targets, macOS 14 deployment target, and resource files unchanged.
- API runtime and Kotlin bytecode target are JDK/JVM 25; enable Spring virtual threads and keep the JVM alive for scheduled work.
- The API is a Spring Modulith modular monolith; direct module-internal access is a test failure.
- Do not implement GitHub OAuth, account persistence, usage sync, battle rules, WebSocket endpoints, Redis, or PvP in this plan.
- Do not transmit prompts, responses, source code, or raw CLI logs.
- DMGs remain on GitHub Releases and landing static assets remain outside Railway.
- Preserve existing historical `docs/superpowers` files; add rather than rewrite historical plans.

## Review Focus

- Moving the Tuist workspace must not break any `.project(path:)` dependency or the DMG script.
- Kotlin, Java, and Gradle toolchains must all target 25 rather than silently compiling for a lower JVM.
- A server start must fail clearly if PostgreSQL/Flyway configuration is invalid, rather than using an in-memory database.
- Modulith verification must reject any production dependency from `realtime` into `battle` internals; the module architecture test remains green in the committed codebase.
- Railway readiness must include database health and cannot become `UP` before Flyway completes.

---

## Planned File Structure

```text
apps/
  macos/
    Workspace.swift
    Projects/...
  web/
    package.json
    next.config.ts
    src/app/page.tsx
services/api/
  build.gradle.kts
  settings.gradle.kts
  gradle.properties
  Dockerfile
  src/main/kotlin/com/pokeailday/...
  src/main/resources/application.yml
  src/test/kotlin/com/pokeailday/...
packages/api-contracts/openapi.yaml
database/migrations/V1__service_metadata.sql
infra/railway/railway.toml
compose.yaml
package.json
pnpm-workspace.yaml
turbo.json
scripts/build-dmg.sh
README.md
```

### Task 1: Establish monorepo root tooling and ignores

**Files:**
- Create: `package.json`, `pnpm-workspace.yaml`, `turbo.json`, `compose.yaml`, `.env.example`
- Modify: `.gitignore`, `README.md`
- Test: root workspace and Compose configuration checks

**Interfaces:**
- Produces root commands `pnpm web:dev`, `pnpm web:build`, `pnpm format:check`, and `pnpm api:test`.
- Produces `docker compose up postgres` with a local PostgreSQL 18 service exposed at `localhost:5432`.

- [ ] **Step 1: Write root scripts and an initially failing workspace check**

Create `package.json` scripts that invoke the web package and Gradle wrapper through their final paths. Add a shell check that asserts `pnpm-workspace.yaml` includes `apps/*` and `packages/*` but never treats `services/api` as a Node package.

- [ ] **Step 2: Run the workspace check to verify it fails before root files exist**

Run: `test -f package.json && test -f pnpm-workspace.yaml`

Expected: FAIL because the root workspace files do not exist.

- [ ] **Step 3: Implement root tool files and local PostgreSQL Compose service**

Use PostgreSQL 18 with named volume `pokeailday-postgres-data`, database/user/password values only from `.env`, and a health check using `pg_isready`. Add Node/Gradle/Docker artifacts, local environment files, and generated Modulith documentation to `.gitignore` without ignoring source configuration.

- [ ] **Step 4: Verify root tooling syntax**

Run: `pnpm install --lockfile-only && docker compose config`

Expected: both commands succeed without starting containers.

- [ ] **Step 5: Commit**

```bash
git add package.json pnpm-workspace.yaml turbo.json compose.yaml .env.example .gitignore README.md pnpm-lock.yaml
git commit -m "chore: establish monorepo tooling"
```

### Task 2: Move the macOS workspace without changing app behavior

**Files:**
- Move: `Workspace.swift` → `apps/macos/Workspace.swift`
- Move: `Projects/` → `apps/macos/Projects/`
- Move: `scripts/build-dmg.sh` → `apps/macos/scripts/build-dmg.sh`
- Modify: `README.md`, `apps/macos/scripts/build-dmg.sh`
- Test: existing macOS build and unit-test commands from `apps/macos`

**Interfaces:**
- Produces `apps/macos/PokeAIlday.xcworkspace` from `cd apps/macos && tuist generate --no-open`.
- Produces `apps/macos/build/pokeAIlday.dmg` from `apps/macos/scripts/build-dmg.sh`.

- [ ] **Step 1: Record baseline macOS build and test results**

Run: `tuist generate --no-open && xcodebuild -workspace PokeAIlday.xcworkspace -scheme PokeAIlday -destination 'platform=macOS' build && xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetDomain -destination 'platform=macOS' test && xcodebuild -workspace PokeAIlday.xcworkspace -scheme TokenUsageTrackingTests -destination 'platform=macOS' test`

Expected: all commands pass before the move; record any existing environmental failure verbatim.

- [ ] **Step 2: Move the complete Tuist workspace as one tree**

Move `Workspace.swift` and the full `Projects` tree to `apps/macos`. Preserve each `Project.swift` relative `.project(path:)` string because its relationship to sibling projects remains unchanged after the whole tree moves.

- [ ] **Step 3: Make the DMG build script location-independent**

Update `apps/macos/scripts/build-dmg.sh` to resolve `apps/macos` from its own location, run Tuist there, and keep build artifacts below `apps/macos/build`.

- [ ] **Step 4: Run the macOS regression suite from its final location**

Run: `cd apps/macos && tuist generate --no-open && xcodebuild -workspace PokeAIlday.xcworkspace -scheme PokeAIlday -destination 'platform=macOS' build && xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetDomain -destination 'platform=macOS' test && xcodebuild -workspace PokeAIlday.xcworkspace -scheme TokenUsageTrackingTests -destination 'platform=macOS' test`

Expected: same passing suite as baseline.

- [ ] **Step 5: Commit**

```bash
git add -A apps/macos Workspace.swift Projects scripts/build-dmg.sh README.md
git commit -m "refactor: move macOS app into monorepo"
```

### Task 3: Add the static web application boundary

**Files:**
- Create: `apps/web/package.json`, `apps/web/next.config.ts`, `apps/web/tsconfig.json`, `apps/web/src/app/layout.tsx`, `apps/web/src/app/page.tsx`, `apps/web/src/app/globals.css`
- Test: `apps/web` production build

**Interfaces:**
- Produces a statically exportable Next.js application with a placeholder page that links to the product documentation and does not call the API.

- [ ] **Step 1: Write a failing static build check**

Run: `pnpm --dir apps/web build`

Expected: FAIL because the web workspace does not exist.

- [ ] **Step 2: Create the minimal static Next.js app**

Configure static output, TypeScript strict mode, and a Korean placeholder page identifying the site as pre-release. Do not add analytics, authentication, API routes, database access, or a download asset.

- [ ] **Step 3: Verify the static artifact**

Run: `pnpm --dir apps/web build && test -f apps/web/out/index.html`

Expected: PASS.

- [ ] **Step 4: Commit**

```bash
git add apps/web package.json pnpm-lock.yaml
git commit -m "feat: add static landing app boundary"
```

### Task 4: Bootstrap the Kotlin/JVM 25 Spring Modulith API

**Files:**
- Create: `services/api/settings.gradle.kts`, `services/api/build.gradle.kts`, `services/api/gradle.properties`, `services/api/gradlew`, `services/api/gradle/wrapper/*`, `services/api/Dockerfile`
- Create: `services/api/src/main/kotlin/com/pokeailday/PokeAIldayApplication.kt`
- Create: `services/api/src/main/kotlin/com/pokeailday/{identity,usage,progression,roster,battle,matchmaking,realtime,platform}/ModuleMetadata.kt`
- Create: `services/api/src/main/resources/application.yml`, `services/api/src/main/resources/application-local.yml`
- Create: `services/api/src/test/kotlin/com/pokeailday/ModulithArchitectureTests.kt`, `services/api/src/test/kotlin/com/pokeailday/ApplicationContextTests.kt`
- Test: Gradle test suite and container build

**Interfaces:**
- Produces `com.pokeailday.PokeAIldayApplication` annotated with `@SpringBootApplication` and `@Modulithic(systemName = "PokeAIlday")`.
- Produces Actuator `GET /actuator/health` and module architecture validation.

- [ ] **Step 1: Write failing Kotlin compile and architecture tests**

Create tests that call `ApplicationModules.of(PokeAIldayApplication::class.java).verify()` and boot the application with a PostgreSQL Testcontainers datasource. Model the public surface of each module explicitly, especially the `battle` API exposed to `matchmaking` and `realtime`; no committed fixture may import another module's `internal` package just to force a failure.

- [ ] **Step 2: Run the API test task to verify it fails**

Run: `./gradlew -p services/api test`

Expected: FAIL because the Gradle project and application class do not exist.

- [ ] **Step 3: Implement JVM 25 Spring Boot and Modulith configuration**

Configure the Gradle Java toolchain and Kotlin `JvmTarget` as `25`, enforce matching targets, and use Spring Boot 4.1.2, Kotlin 2.4.21, Spring Modulith 2.1.1, Actuator, JDBC/jOOQ, Flyway, PostgreSQL, Testcontainers, and Modulith test dependencies. Enable `spring.threads.virtual.enabled=true` and `spring.main.keep-alive=true` in runtime configuration. Define closed Kotlin module metadata with explicit allowed dependencies from `docs/architecture/modulith.md`; expose only module API packages and keep implementation packages internal. Configure jOOQ runtime integration only; defer code generation until a domain schema exists.

- [ ] **Step 4: Add application health and Railway container behavior**

Expose only Actuator health/readiness endpoints, require PostgreSQL in non-test profiles, and explicitly include `db` in the readiness health group after Flyway runs. Build a non-root JDK 25 runtime image. The Docker image must accept Railway's `PORT`, terminate gracefully, and not embed credentials.

- [ ] **Step 5: Run API and container verification**

Run: `docker compose up -d postgres && ./gradlew -p services/api test && ./gradlew -p services/api bootRun --args='--spring.profiles.active=local'`

Expected: tests pass; `/actuator/health` reports UP once PostgreSQL is healthy. Stop the foreground process and run `docker build -t pokeailday-api:local services/api`.

- [ ] **Step 6: Commit**

```bash
git add services/api compose.yaml .env.example
git commit -m "feat: add spring modulith api foundation"
```

### Task 5: Establish Flyway and API contract foundations

**Files:**
- Create: `database/migrations/V1__service_metadata.sql`
- Create: `packages/api-contracts/openapi.yaml`, `packages/api-contracts/README.md`
- Modify: `services/api/build.gradle.kts`, `services/api/src/main/resources/application.yml`
- Create: `services/api/src/test/kotlin/com/pokeailday/platform/FlywayMigrationTests.kt`
- Test: Flyway migration integration test and OpenAPI syntax validation

**Interfaces:**
- Produces canonical database migrations at `database/migrations/`, added to the API resource classpath as `classpath:migrations`.
- Produces a versioned OpenAPI document for `GET /v1/status` with no authentication or domain data.

- [ ] **Step 1: Write failing Flyway and OpenAPI checks**

Create a Testcontainers test that starts an empty PostgreSQL database and asserts Flyway applied version `1` and created `service_metadata`. Add an OpenAPI linter command that fails on an invalid or missing `/v1/status` response schema.

- [ ] **Step 2: Run checks to verify they fail**

Run: `./gradlew -p services/api test --tests '*FlywayMigrationTests' && pnpm exec @redocly/cli lint packages/api-contracts/openapi.yaml`

Expected: FAIL because the migration and contract do not exist.

- [ ] **Step 3: Implement the canonical migration and status endpoint**

Create `service_metadata` with a stable string key, JSONB value, and UTC timestamp. Configure Gradle resources so root `database/migrations` is packaged as `classpath:migrations`. Implement `GET /v1/status` to return service name, API version, and build revision without database secrets or user data; keep the handler in the `platform` module.

- [ ] **Step 4: Verify migrations and contract**

Run: `./gradlew -p services/api test && pnpm exec @redocly/cli lint packages/api-contracts/openapi.yaml`

Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add database/migrations packages/api-contracts services/api package.json pnpm-lock.yaml
git commit -m "feat: add database and api contract foundation"
```

### Task 6: Add Railway configuration, change-aware CI, and repository documentation

**Files:**
- Create: `infra/railway/railway.toml`, `infra/railway/README.md`, `.github/workflows/ci.yml`
- Modify: `README.md`, `docs/README.md`, `docs/operations/capacity-and-cost.md`
- Test: Railway config parse, Gradle test, web build, macOS build command documentation review

**Interfaces:**
- Produces a Railway service configuration with `services/api/Dockerfile`, `/actuator/health/readiness`, no committed secrets, and explicit restart policy.
- Produces CI jobs independently named `macos`, `web`, `api`, `contract`, and `docs`.

- [ ] **Step 1: Write failing repository layout checks**

Create a shell test that requires each monorepo root listed in the spec and rejects legacy root `Projects/` and `Workspace.swift` after migration. Add CI path filters so a docs-only change does not build all applications.

- [ ] **Step 2: Implement Railway and CI configuration**

Configure Railway to build the API Dockerfile, bind the platform port, probe readiness, use environment variables for datasource and secrets, and never host DMGs. Configure CI to install pnpm dependencies once, run static web build, API Gradle tests, contract lint, and macOS Tuist tests only when their paths change.

- [ ] **Step 3: Document local commands and operational handoff**

Update README with final directory layout, local Postgres/API/web/macOS commands, and explicit statement that OAuth, sync, and battle features are not yet enabled. Link deployment, cost, Modulith, and contract documentation from `docs/README.md`.

- [ ] **Step 4: Verify repository-level acceptance**

Run: `git diff --check && pnpm web:build && pnpm api:test && pnpm contract:lint && cd apps/macos && tuist generate --no-open && xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetDomain -destination 'platform=macOS' test`

Expected: PASS, with no generated Xcode workspace, build product, environment secret, or Docker volume tracked by Git.

- [ ] **Step 5: Commit**

```bash
git add infra/railway .github/workflows README.md docs package.json pnpm-lock.yaml .gitignore
git commit -m "ci: add monorepo delivery checks"
```

## Self-Review

- Spec coverage: Tasks 1–2 establish the monorepo and preserve the macOS app; Task 3 creates the independent web boundary; Tasks 4–5 provide the JDK 25 Modulith, PostgreSQL, Flyway, and API-contract base; Task 6 makes the result deployable and verifiable.
- Type consistency: API root package is `com.pokeailday`; all Modulith module names match `docs/architecture/modulith.md`; database migrations are always `classpath:migrations`.
- Review focus coverage: Task 2 owns Tuist/DMG regression; Task 4 owns JVM target, PostgreSQL startup, and illegal module-access tests; Task 5 owns Flyway/contract tests; Task 6 owns readiness and CI path isolation.
- Proportion: OAuth, sync, battle engine, matchmaking, WebSocket behavior, and landing content intentionally remain separate future plans because they can be delivered and reviewed independently.
