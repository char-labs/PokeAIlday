# Agent Development Harness

This repository uses a lightweight, tool-neutral agent workflow. `AGENTS.md` is the source of truth for repository boundaries and request handling. The harness uses the existing Makefile and CI rather than introducing another build orchestrator.

Package-specific API rules live in [services/api/AGENTS.md](../../services/api/AGENTS.md): Kotlin file/import boundaries, typed configuration, jOOQ/JPA ownership, commit-time writes and CLOSED module/event contracts. API work must read that file; macOS/web tasks do not preload it. The existing staged guards and `make api-lint` remain unchanged.

Agent skills, including Superpowers, can be used as optional workflow guidance. They are not project dependencies: durable specs, plans, and decisions live in the neutral `docs/specs/`, `docs/plans/`, and `docs/adr/` directories. The pre-commit hook rejects new project docs under `docs/superpowers/` and staged Markdown references to that path.

## Claude Code compatibility

The root `CLAUDE.md` imports `AGENTS.md` using Claude's native import syntax.
`apps/web/CLAUDE.md` and `services/api/CLAUDE.md` import their sibling `AGENTS.md` files for package-specific rules.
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
4. When working in web or API, confirm the corresponding nested CLAUDE/AGENTS instructions load; check the root and package scopes separately.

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

On 2026-11-12, a no-tools API-directory startup probe in both Codex and
Claude Code identified `services/api/AGENTS.md` and its `@PackageInfo`,
`DSLContext`, commit-time JPA-write and `@ConfigurationProperties` rules.
Claude's normal setting-source discovery was retained; a probe with all setting
sources disabled returned unknown instead. Do not infer package-memory loading
from minimal/custom launch modes. This proves instruction visibility in the
checked CLI sessions, not compliance during all future edits or tool availability.

Agent workers must receive the relevant repository policy, scope, owned files,
acceptance criteria, and checks. A worker's isolated context must not be assumed to
contain its parent's conversation or to have invoked the same skills.

References: [instruction imports](https://code.claude.com/docs/en/memory),
[skill locations and symlinks](https://code.claude.com/docs/en/skills),
[agent configuration](https://code.claude.com/docs/en/sub-agents).

## Request flow

1. Classify the request as question/review, small change, multi-step behavior, visual work, or release/deployment.
2. Use `docs/README.md` topic routes, inspect the current contract and code/tests, then any applicable ongoing spec/plan. Read archived evidence only when a requirement or provenance is missing. Establish acceptance criteria before editing.
3. Choose the smallest useful workflow: direct change for a narrow task; a written checklist and incremental implementation for larger work; image generation and visual inspection for raster deliverables.
4. Use one agent by default. Delegate only when authorized or when work is genuinely independent, and assign clear ownership.
5. Run the relevant targeted check, inspect the diff, and report evidence and limitations.

New behavior/policy uses a short approved change spec under
[`sdd-pilot.md`](sdd-pilot.md). Small fixes restore the existing approved contract
without a new dated spec. Current contracts are updated in the same change;
completed change records live in `docs/archive/` and are read on demand.
The template is [`../spec-template.md`](../spec-template.md). Moving history does
not promote incomplete verification or invalidate still-applicable requirements.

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

- `make layout-check`: repository/workspace boundaries and local Markdown file links (URL/heading validity and semantic freshness remain review work).
- `make web-build`: landing page build.
- `make contract-lint`: OpenAPI contract lint.
- `make api-test`: Kotlin API tests.
- `make macos-test`: Tuist generation and macOS domain tests.
- `make check`: all non-macOS checks.

Run only the checks relevant to the change unless the request asks for broader verification. Do not represent an unrun platform check as passing.

## Release boundary

Build and validate release artifacts before asking for approval to publish or deploy. The macOS DMG is unsigned and unnotarized unless the owner's signing credentials were explicitly used; do not distribute it publicly in that state.
