# PokeAIlday Agent Guide

## Product and repository boundaries

- This is an unofficial, non-commercial macOS Pokémon fan pet and a polyglot monorepo.
- Keep token processing local. Never add prompt/response collection, telemetry, or upload of raw CLI logs without an explicit product decision.
- Preserve the boundaries documented in `docs/architecture/monorepo.md`, `docs/architecture/server-and-sync.md`, and `docs/adr/0001-server-platform.md`.
- Read the relevant product/design spec under `docs/specs/` and implementation plan under `docs/plans/` before changing behavior. Treat plans as historical when their work is complete; confirm current code and docs.
- Skills such as Superpowers may guide the workflow, but are optional tooling rather than project prerequisites. Keep durable project artifacts in tool-neutral repository paths (`docs/specs/`, `docs/plans/`, `docs/adr/`, and `docs/operations/`); never create or link project docs under a skill/plugin-named directory.
- For user-visible behavior or domain-rule changes, follow `docs/operations/sdd-pilot.md`: approve a spec before implementation, and update impacted current knowledge docs in the same change. Small maintenance can use a lighter path.
- Keep approved intent separate from observed code behavior. If they conflict, surface evidence and resolve the decision; do not silently make documentation conform to code.
- Use native tooling through existing root Make targets when available. Do not introduce a second root orchestrator.

## Classify each request

Before acting, identify the request shape and use the matching path:

| Request                              | Path                                                                                                                                                                                         |
| ------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Question, diagnosis, or review       | Inspect relevant evidence and report findings. Do not change files unless asked.                                                                                                             |
| Small, clear code change             | Identify affected package and acceptance criteria, make the narrow change, run the targeted check.                                                                                           |
| New behavior or multi-package change | Inspect current implementation and relevant docs, write/update a short design and implementation checklist, then implement in reviewable slices.                                             |
| Visual or image work                 | Confirm target surface and dimensions from context, use image generation when a raster asset is requested, and inspect final output.                                                         |
| Deployment or release                | Verify environment, credentials, signing, and target first. Prepare and validate the deliverable; request user approval before publishing or deploying unless already explicitly authorized. |

If requirements materially affect architecture, privacy, data migration, or public product claims, surface the decision before implementing. For routine details, choose the least surprising option consistent with existing conventions and record the choice.

## Agent and hook policy

- Before editing a package, read its nested `AGENTS.md`. API-specific persistence, Kotlin, configuration and module rules live in `services/api/AGENTS.md`; web rules live in `apps/web/AGENTS.md`.

- Use one primary agent by default. Delegate only when the user asks for agents/parallel work or when independent tasks can be safely separated; define file ownership and integrate/review results yourself.
- Keep delegated tasks bounded, with their own acceptance criteria and no overlapping edits where possible.
- Hooks are fast guardrails, not substitutes for review or CI. Run only the hook relevant to changed files and the requested scope.
- Never allow a hook to rewrite or discard user changes. Do not run destructive cleanup commands.
- Do not commit, push, publish, or deploy unless the user explicitly asks. A request to push authorizes the necessary commit and push for the requested work.

## Verification and handoff

- Do not claim checks passed unless they were run and passed. Report skipped checks and environmental blockers explicitly.
- Prefer targeted checks first; use `make check` for broad non-macOS validation and `make macos-test` for macOS changes when the required tools are available.
- Before marking a feature spec verified, check acceptance-criteria evidence, documentation impact, and internal links; update or supersede specs when later behavior changes.
- Review `git diff` and `git diff --check` before handoff. Keep commits focused and describe the result, checks, and remaining risks.
- For deployment, preserve the documented unsigned/unnotarized DMG boundary; never imply it is publicly distributable until signed and notarized.
