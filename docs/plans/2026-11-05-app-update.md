# App update implementation

Approved spec: [app update design](../specs/2026-11-05-app-update-design.md).

1. Add a CLOSED distribution module, release/policy entities extending BaseEntity, typed jOOQ queries/JpaRepository writes, public check API and a disabled-by-default mutation gate. Test numeric version/compatibility selection and persistence/filter behavior.
2. Add update identity/state/progress models and a testable coordinator in an AppUpdates platform framework. Pin Sparkle 2.10.1, validate release/feed identity and keep real installation disabled until explicit signing configuration is present.
3. Implement a custom Sparkle user driver, durable-store preparation callback, server-426 handling, request build headers and update UI. Preserve the other session's battle UI modifications.
4. Test policy/coordinator failure and cancellation paths with mocked transport/engine, render the update screen offscreen, run API/macOS checks and app build. Do not launch or replace the production app.
5. Update OpenAPI, user/operations docs, dependency notices and deployment preflight. Report any real signed-install checks that cannot run in this environment.

## Implementation and evidence — 2026-11-05

Steps 1–5 implemented. [Operations guide](../operations/app-updates.md) records configuration, release preparation, failure handling and deployment boundaries. [macOS controls](../guides/macos-controls.md#앱-업데이트) records user actions. OpenAPI and Sparkle notices are updated.

| Acceptance area | Evidence |
| --- | --- |
| Numeric build/OS, compatible selection, disabled minimum and rejected publication | `AppUpdateServiceTest` |
| Real PostgreSQL migration, committed JPA writes/jOOQ reads, policy update, soft-delete, public check and 426 exceptions | `AppDistributionIntegrationTest` |
| CLOSED modules and named API contracts | `ModulithArchitectureTests` |
| Required policy cache, optional dismissal, duplicate check/install, progress, cancellation, untrusted target, preparation failure and malformed/stale 426 | `AppUpdateCoordinatorTests` (8 tests; mock engine, no real installation) |
| Atomic activity checkpoint, retained pending batch and actual write failure | `ActivityOutboxTests.updateCheckpointPreservesPendingBatchesAndReportsWriteFailure` |
| Required/progress dot UI | `HGSSVisualAuditTests.updateOfferAndDownloadProgressRenderOffscreen`, generated images inspected |

Checks run successfully:

- `make api-lint`: passed (formatter restricted to newly owned distribution files and the edited module architecture test).
- `make api-test`: 103 tests, zero failures/errors/skips. Compiler reports two redundant-nullability warnings in the new module; no test failures.
- `make contract-lint layout-check`: passed.
- `make macos-test`: 48 domain + 11 tracking + 46 presentation + 8 updater tests passed; after adding checkpoint failure coverage, domain rerun passed 49 tests (114 total across the final suites). Presentation rerun after support guidance passed 46 tests.
- App build: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -workspace apps/macos/PokeAIlday.xcworkspace -scheme PokeAIlday -destination 'platform=macOS' build` passed. A direct first attempt without DEVELOPER_DIR failed because the machine default selects CommandLineTools; the explicit Xcode rerun passed.
- `git diff --check`: passed.

Not verified: real signed archive/feed installation, replacement/relaunch, code-signing/notarization and production hosting. The updater remains disabled by default. No production pet app was launched and no release was published. These deployment checks remain required before claiming end-to-end update verification. No commit or push was requested for this feature.
