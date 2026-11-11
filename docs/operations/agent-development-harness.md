# Agent Development Harness

This repository uses a lightweight, tool-neutral agent workflow. `AGENTS.md` is the source of truth for repository boundaries and request handling. The harness uses the existing Makefile and CI rather than introducing another build orchestrator.

Independent module follow-up work uses persistent after-commit events; see
[module event operations](module-events.md). Keep primary state/receipts atomic,
use idempotent version-aware consumers, and verify failure recovery and rollback.

External API configuration uses immutable `@ConfigurationProperties` data classes
registered by application scanning. Inject a prefix-scoped properties object instead
of individual `@Value` strings. Keep existing keys, defaults and validation behavior;
override `toString()` to redact secret-bearing configuration objects.
The staged Kotlin/Java import guard also rejects `@Value(...)` injection to prevent
regression to string-based individual property injection.

Keep each top-level Kotlin type in its own matching file, including DTOs and
repository interfaces. Controllers and filters delegate use cases to application
services; SQL and database clients belong in infrastructure adapters. Services
access persistence through repository contracts. `ApiSourceArchitectureTests`
checks type/file naming and database-client placement without requiring a DB.

Kotlin and Java imports must name individual types or members. Wildcard imports
(including Java static wildcard imports) are prohibited. The pre-commit hook
checks the staged contents of `.kt`, `.kts`, and `.java` files and rejects wildcard
imports without changing files. Configure IDE imports to keep explicit imports
even when many types from the same package are referenced.

`make api-lint` runs Gradle `ktlintCheck` for Kotlin sources and build scripts.
The API CI job and `make check` include this non-mutating check. API-local
`.editorconfig` enables the no-wildcard-imports rule and prevents IntelliJ from
collapsing imports. Do not run `ktlintFormat` on files owned by another active
session. Existing style violations must be reported rather than automatically
reformatting in-progress source files. Java remains covered by the staged import
guard, since ktlint checks Kotlin only.

The Gradle plugin is pinned to 14.2.0 and ktlint to 1.8.0. Its tool configurations
keep Kotlin 2.2.21, matching the embedded parser, independently of the application's
Spring-managed Kotlin version. Do not remove this isolation when updating the
application Kotlin BOM. Initial adoption exposes existing source/test style debt;
the check remains blocking, with no baseline or ignored failures hiding violations.

Agent skills, including Superpowers, can be used as optional workflow guidance. They are not project dependencies: durable specs, plans, and decisions live in the neutral `docs/specs/`, `docs/plans/`, and `docs/adr/` directories. The pre-commit hook rejects new project docs under `docs/superpowers/` and staged Markdown references to that path.

## Claude Code compatibility

The root `CLAUDE.md` imports `AGENTS.md` using Claude's native import syntax.
`apps/web/CLAUDE.md` imports its sibling `AGENTS.md` for package-specific rules.
Common rules remain in `AGENTS.md`; do not maintain a second copy in Claude files.
This explicit bridge also works when a user-level `CLAUDE.md` prevents the default
AGENTS.md fallback. Instructions can still be excluded by managed settings or
minimal launch modes; the bridge does not override those controls.

Expose existing local shared skills for this checkout:

```sh
make claude-setup
```

The optional setup links skill directories containing `SKILL.md` from
`~/.agents/skills` and `~/.codex/skills` into the ignored `.claude/skills/` directory.
Shared skills take priority when both roots contain the same name. Existing entries,
including broken links, are preserved; inspect them manually if their target moves.
Alias symlinks and hidden system skills are skipped. No user settings, permissions,
plugin registrations, source skills, or existing skill entries are changed.
Run setup again to discover newly installed skills; a new clone needs its own setup.
No optional skill is required to build or test this repository.

Claude-native user skills in `~/.claude/skills`, agents in `~/.claude/agents`, and
enabled Claude plugins keep their existing discovery behavior. Project agents, if
added later, belong in `.claude/agents/`. No custom project agents existed when this
bridge was introduced, so setup does not invent agents or copy vendor definitions.
Codex plugin caches are not scanned: reading a Codex skill does not make its tools,
connectors, or running agents available in Claude. Install a Claude-native equivalent
when required rather than copying an entire plugin cache.

Start a new Claude Code session from the repository and check:

1. `/memory`: the root `CLAUDE.md` and imported `AGENTS.md` are loaded.
2. `/skills`: linked skills and the expected enabled Claude plugin skills appear.
3. `/agents`: available built-in, user, project and plugin agents appear.
4. When working on the web package, read a file there and confirm its nested instructions load.

Skill links and session visibility are different checks. If a requested name is
missing from the session summary, inspect `.claude/skills/<name>/SKILL.md` and read
it directly when present. Large installed catalogs can have abbreviated discovery
summaries; do not claim every linked skill was advertised or executed.

On 2026-11-10, local setup created 22 valid links. A read-only Claude Code 2.1.319
check confirmed the imported repository policy, `ponytail`, `brandkit`,
`security-audit`, and available built-in/plugin agent descriptions. `orchestration`
was not reported in that session's skill summary even though its link resolved;
use the explicit-read fallback above. This check did not invoke workers, execute
skill workflows, or prove that every external tool required by a skill is available.

Agent workers must receive the relevant repository policy, scope, owned files,
acceptance criteria, and checks. A worker's isolated context must not be assumed to
contain its parent's conversation or to have invoked the same skills.

References: [instruction imports](https://code.claude.com/docs/en/memory),
[skill locations and symlinks](https://code.claude.com/docs/en/skills),
[agent configuration](https://code.claude.com/docs/en/sub-agents).

## Request flow

1. Classify the request as question/review, small change, multi-step behavior, visual work, or release/deployment.
2. Inspect the relevant code, current docs, and any matching design or implementation plan. Establish acceptance criteria before editing.
3. Choose the smallest useful workflow: direct change for a narrow task; a written checklist and incremental implementation for larger work; image generation and visual inspection for raster deliverables.
4. Use one agent by default. Delegate only when authorized or when work is genuinely independent, and assign clear ownership.
5. Run the relevant targeted check, inspect the diff, and report evidence and limitations.

For the SDD pilot, behavior and domain-rule changes follow
[`sdd-pilot.md`](sdd-pilot.md): an approved spec is the implementation contract,
and affected current project knowledge is updated in the same change. The spec
template is at [`../spec-template.md`](../spec-template.md).
The pilot verifies freshness manually during review; it does not claim that code
alone can recover product intent.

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
