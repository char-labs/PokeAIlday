# Polyglot Monorepo Orchestration Design

## Intent

Keep PokeAIlday as a polyglot monorepo without making a JavaScript task runner
the prerequisite for Swift or Kotlin work. The repository currently has one
Node application and one Gradle service, so Turborepo adds task-graph machinery
without any cross-package build graph to optimize.

## Chosen approach

- Keep `pnpm-workspace.yaml` for `apps/web` and future TypeScript packages.
- Keep `services/api` as an independent Gradle build until a reusable Kotlin
  Battle Core exists; then introduce a Gradle multi-project build within
  `services/api`.
- Replace `turbo.json` and the `turbo` dependency with a root `Makefile`.
- Make targets are the language-neutral developer interface; they delegate to
  pnpm, Gradle, and Tuist without hiding those native commands.
- CI invokes the same Make targets where the runner has the required tool.

## Constraints

- Do not add a root Gradle composite build: Swift and Node projects gain no
  dependency-resolution value from it.
- Do not add a new task-runner runtime such as Nx, Moon, Bazel, or Just.
- `make api-test` must not require Node or pnpm.
- `make web-build` and `make contract-lint` may require pnpm.
- `make macos-test` must run from `apps/macos`, set a usable `DEVELOPER_DIR`
  by default, and use the `TokenUsageTracking` scheme (which contains the
  `TokenUsageTrackingTests` target).
- Docker builds from the repository root so Flyway migrations are packaged.

## Verification

- Install Tuist and run the macOS build plus PetDomain and TokenUsageTracking
  test schemes.
- Start OrbStack, run all Gradle tests including Flyway Testcontainers, build
  the Docker image with `docker build -f services/api/Dockerfile .`, and query
  local readiness.
- Run `make check` for layout, web, contract, and API verification.
