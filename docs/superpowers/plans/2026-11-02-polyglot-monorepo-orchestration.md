# Polyglot Monorepo Orchestration Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove unnecessary Turbo tooling, establish Makefile-based root commands, and close the Tuist/Docker verification gaps.

**Architecture:** Keep each ecosystem's native build system independent and make the repository root a thin orchestration layer. The Makefile delegates to pnpm for web/contracts, Gradle for API, and Tuist/Xcode for the macOS app.

**Tech Stack:** GNU Make, pnpm, Next.js, Gradle 9.8.2, Kotlin/JVM 25, Spring Boot, Tuist, Xcode, Docker/OrbStack.

**Spec:** `docs/superpowers/specs/2026-11-02-polyglot-monorepo-orchestration-design.md`

## Global Constraints

- `services/api` remains an independent Gradle build.
- No Turbo, Nx, Moon, Bazel, or root Gradle composite build.
- Root Docker build context must include `database/migrations`.
- Native commands remain documented and usable.

## Review Focus

- `make api-test` must execute without Node installed.
- `make check` must fail if a legacy root Swift workspace returns.
- Docker image must contain the Flyway migration and expose readiness only after PostgreSQL is usable.
- Tuist move must preserve all macOS schemes.

### Task 1: Replace Turbo with root Make targets

**Files:** Modify `package.json`, `.gitignore`, `README.md`; create `Makefile`; delete `turbo.json`.

- [ ] Write a failing `make help` check.
- [ ] Add `help`, `web-build`, `contract-lint`, `api-test`, `macos-test`, `layout-check`, and `check` targets; remove Turbo from package metadata and lockfile.
- [ ] Verify `make check` and confirm `pnpm why turbo` reports no dependency.
- [ ] Commit with `refactor: use make for monorepo orchestration`.

### Task 2: Repair local verification prerequisites

**Files:** Modify `README.md`, `infra/railway/README.md` only if exact commands change.

- [ ] Install Tuist through Homebrew and start OrbStack if its Docker socket is unavailable.
- [ ] Run macOS generation/build/domain tests, all API tests, API readiness against Compose PostgreSQL, and `docker build -f services/api/Dockerfile .`.
- [ ] Record only persistent environmental limitations, otherwise document the verified commands.
- [ ] Commit documentation changes if needed.

### Task 3: Align CI with root orchestration

**Files:** Modify `.github/workflows/ci.yml`.

- [ ] Make the web, contract, API, and macOS jobs call their corresponding Make targets.
- [ ] Verify workflow YAML and run all non-macOS local targets.
- [ ] Commit with `ci: align checks with make targets`.

## Self-Review

- The plan removes only redundant Node orchestration; workspace boundaries, Gradle isolation, and deployment boundaries remain intact.
- Each supported platform continues to use its native build system beneath a shared, optional root command surface.
