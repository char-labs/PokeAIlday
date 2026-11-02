# Agent Development Harness

This repository uses a lightweight, tool-neutral agent workflow. `AGENTS.md` is the source of truth for repository boundaries and request handling. The harness uses the existing Makefile and CI rather than introducing another build orchestrator.

## Request flow

1. Classify the request as question/review, small change, multi-step behavior, visual work, or release/deployment.
2. Inspect the relevant code, current docs, and any matching design or implementation plan. Establish acceptance criteria before editing.
3. Choose the smallest useful workflow: direct change for a narrow task; a written checklist and incremental implementation for larger work; image generation and visual inspection for raster deliverables.
4. Use one agent by default. Delegate only when authorized or when work is genuinely independent, and assign clear ownership.
5. Run the relevant targeted check, inspect the diff, and report evidence and limitations.

## Hooks

The optional Git pre-commit hook checks staged whitespace and, when Prettier is already installed, checks staged Markdown formatting. It does not modify files or run the full test suite. CI remains authoritative for builds and tests.

Enable it in this checkout:

```sh
sh scripts/setup-agent-harness.sh
```

The script sets the local Git `core.hooksPath` to `.githooks`; it does not change global Git configuration. To disable it later:

```sh
git config --local --unset core.hooksPath
```

## Existing validation commands

- `make layout-check`: repository and workspace boundaries.
- `make web-build`: landing page build.
- `make contract-lint`: OpenAPI contract lint.
- `make api-test`: Kotlin API tests.
- `make macos-test`: Tuist generation and macOS domain tests.
- `make check`: all non-macOS checks.

Run only the checks relevant to the change unless the request asks for broader verification. Do not represent an unrun platform check as passing.

## Release boundary

Build and validate release artifacts before asking for approval to publish or deploy. The macOS DMG is unsigned and unnotarized unless the owner's signing credentials were explicitly used; do not distribute it publicly in that state.
