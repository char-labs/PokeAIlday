# PokeAIlday Agent Guide

## Product and repository boundaries

- Develop shared desktop features, bug fixes, UI changes and analytics for both macOS and Windows in the same task by default. Check both implementations and contracts, adapt to native platform conventions, and test and report each separately. Respect an explicit single-platform scope. Document OS-specific exceptions and verification gaps. Read `apps/windows/AGENTS.md` before Windows changes.

- This is an unofficial, non-commercial macOS and Windows Pokémon fan pet and a polyglot monorepo.
- Keep token processing local. Never add prompt/response collection, telemetry, or upload of raw CLI logs without an explicit product decision.
- Preserve the boundaries documented in `docs/architecture/monorepo.md`, `docs/architecture/server-and-sync.md`, and `docs/adr/0001-server-platform.md`.
- Start with the matching current domain/architecture/guide contract linked from `docs/README.md`, then affected code/tests. Read an applicable active spec/plan under `docs/specs/` or `docs/plans/` for ongoing changes. Search file names/topics first; do not preload whole directories. Read `docs/archive/` only for a missing requirement, approval provenance, regression or execution evidence.
- Skills such as Superpowers may guide the workflow, but are optional tooling rather than project prerequisites. Keep durable project artifacts in tool-neutral repository paths (`docs/specs/`, `docs/plans/`, `docs/adr/`, and `docs/operations/`); never create or link project docs under a skill/plugin-named directory.
- For user-visible behavior or domain-rule changes, follow `docs/operations/sdd-pilot.md`: approve a short change spec before implementing new behavior/policy, and update impacted current contracts in the same change. Restoring already-approved behavior and small maintenance reuse the existing contract/tests without a new dated spec. Archived records retain original intent/evidence but are not a second current contract to update on every change.
- Keep approved intent separate from observed code behavior. If they conflict, surface evidence and resolve the decision; do not silently make documentation conform to code.
- Use native tooling through existing root Make targets when available. Do not introduce a second root orchestrator.

## Classify each request

Before acting, identify the request shape and use the matching path:

| Request                              | Path                                                                                                                                                                                         |
| ------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Question, diagnosis, or review       | Inspect relevant evidence and report findings. Do not change files unless asked.                                                                                                             |
| Small, clear code change             | Identify affected package and acceptance criteria, make the narrow change, run the targeted check.                                                                                           |
| New behavior or multi-package change | Inspect current implementation and relevant docs, write/update a short design and implementation checklist, then implement in reviewable slices.                                             |
| Visual or image work                 | For original-game recreations, use the source assets and check the rendered result against the reference. Create custom artwork only when explicitly requested.                              |
| Deployment or release                | Verify environment, credentials, signing, and target first. Prepare and validate the deliverable; request user approval before publishing or deploying unless already explicitly authorized. |

For HeartGold reproductions, start with the pinned source in `.agents/references/heartgold-sources.md` and the existing extraction scripts. Record the source revision and resource IDs. Verify artwork and animation timing separately. If a source asset is missing, report the gap and ask before substituting custom art.

If requirements materially affect architecture, privacy, data migration, or public product claims, surface the decision before implementing. For routine details, choose the least surprising option consistent with existing conventions and record the choice.

## Agent and hook policy

- Before editing a package, read its nested `AGENTS.md`. API-specific persistence, Kotlin, configuration and module rules live in `services/api/AGENTS.md`; web rules live in `apps/web/AGENTS.md`; Windows app rules (no UI-thread blocking, no polling, bounded memory, soak check) live in `apps/windows/AGENTS.md`.

- Use one primary agent by default. Delegate only when the user asks for agents/parallel work or when independent tasks can be safely separated; define file ownership and integrate/review results yourself.
- Keep delegated tasks bounded, with their own acceptance criteria and no overlapping edits where possible.
- Hooks are fast guardrails, not substitutes for review or CI. Run only the hook relevant to changed files and the requested scope.
- Never allow a hook to rewrite or discard user changes. Do not run destructive cleanup commands.
- Do not commit, push, publish, or deploy unless the user explicitly asks. A request to push authorizes the necessary commit and push for the requested work.
- When asked to merge a PR, merge it through GitHub, not by pushing to `main`: approve it with `gh pr review <number> --approve --body "LGTM"`, then run `gh pr merge <number> --rebase` so the English commit messages and linear history stay. Merge stacked PRs base first and retarget the next PR to `main` before merging it.

## Local harness (optional)

`make harness-sync` (also part of `make claude-setup`) installs the owner's harness from the Obsidian vault folder `PokeAIlday/` when it exists: skills in `.claude/skills/` and `.agents/skills/`, the `ui-qa` and `crash-audit` agents in `.claude/agents/` and `.codex/agents/`, and rules. HeartGold source maps are linked at `.agents/references/`. Claude Code loads `.claude/rules/` itself. Other agents: before editing these paths, read the matching rule in `.agents/rules/`; skip this when the folder is absent. Repository contracts win over a rule that disagrees.

| Path                                                                                                                                                                                                 | Rule                                    |
| ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------- |
| `apps/macos/Projects/Platform/DesktopPetWindow/**`; Presentation `PetView`, `PixelGamePanelPresenter`, `PetDisplayPreferences`, `HGSSFieldExclamation`                                               | `pet-window.md`                         |
| `apps/macos/Projects/Domains/Pet/Presentation/Sources/**`                                                                                                                                            | `hgss-ui-layout.md`, `game-director.md` |
| `apps/macos/Projects/Platform/TokenUsageTracking/**`                                                                                                                                                 | `session-activity.md`                   |
| `**/localization-*.json`, `**/L10n.swift`                                                                                                                                                            | `localization.md`                       |
| `apps/macos/Projects/Domains/Pet/Presentation/Sources/**`, `**/localization-*.json`, `apps/web/src/app/**`                                                                                           | `ux-writing.md`                         |
| `apps/macos/Projects/Platform/LocalTrade/**`; Domain `TradeExchange`, `PokemonLegality`, `LocalGameSaveStore`, `LocalSaveCipher`, `TrainerGame+Codec`; Presentation `TradeCenter`, `HGSSTradeScreen` | `trade-and-save.md`                     |
| Domain `Sources/Local*.swift`, `Sources/TrainerGame+*.swift`; Presentation `RecoveryItemPanel`                                                                                                       | `game-rules.md`                         |
| `apps/macos/Projects/Domains/Pet/Presentation/Tests/**`                                                                                                                                              | `presentation-tests.md`                 |
| `apps/macos/Projects/Domains/Pet/Presentation/Sources/**`, `apps/macos/Projects/App/Sources/**`, `apps/macos/Projects/Platform/**/Sources/**`; crash reports (`crash-audit` agent)                   | `crash-safety.md`                       |
| `apps/windows/**`                                                                                                                                                                                    | `windows-runtime.md`                    |

## Verification and handoff

- Do not claim checks passed unless they were run and passed. Report skipped checks and environmental blockers explicitly.
- GitHub Actions is reserved for server (`services/api`) CI/CD. Run web deploys, macOS builds, tests and releases, and all other checks locally through the Make targets; do not add workflows for them.
- Never interrupt the user's typing. Anything that opens a window on their Mac can take the keyboard: `xcodebuild test` for `PetPresentation` or `DesktopPetWindow`, `make macos-test`, `make ui-check`, `make web-footage`, launching or quitting the app, and GUI automation such as `orca computer`. Ask first and wait for a yes each time; a request to fix or test something is not that yes. Finish everything that needs no window first (`build-for-testing`, `PetDomain` and other non-UI schemes, headless browsers), then run the window steps once in a single batch. Without a yes, report them as not run.
- Prefer targeted checks first; use `make check` for broad non-macOS validation and `make macos-test` for macOS changes when the required tools are available.
- For in-app What's New and update feed notes, follow the [app update copy policy](docs/operations/app-updates.md#앱-업데이트-문구-작성-기준). Summarize visible changes and required user actions in short sentences. Each version bump also adds that version's Lounge TV news (`AppVersionNotice.newsByVersion`, with English); `scripts/release-preflight.py` fails without it. Record implementation details in commits, specs, or QA notes. Public GitHub release descriptions follow the existing release-writing practice.
- For every macOS release, build the DMG with `apps/macos/scripts/build-dmg.sh` using the designated production Mixpanel project token (`POKEAILDAY_MIXPANEL_TOKEN_RELEASE`). Follow the [release configuration instructions](docs/operations/app-updates.md) on fresh checkouts. The built app and the app inside the candidate DMG must both pass the pinned project check in `scripts/release_analytics.py`. If the token is missing or mismatched, restore the production configuration and rebuild before publishing. Keep the token value out of Git.
- Before publishing a macOS DMG or Sparkle feed, run `make macos-release-verify` and the isolated native install/update matrix in `docs/operations/app-updates.md`. Record the previous and candidate builds, relaunch, and save continuity. Stop publication on any failed or unverified release check.
- When publishing a macOS release, upload the DMG and its `.sha256` to both `char-yb/PokeAIlday-downloads` and this repository. Here, tag the build commit `vX.Y.Z`, push the tag, and create the `PokeAIlday vX.Y.Z` GitHub release with the same files. Re-download the public DMG and compare SHA-256 and size before publishing the feeds. Before reporting the release, confirm on the remote that the tag points to the build commit (`git ls-remote --tags origin vX.Y.Z`) and that `PokeAIlday vX.Y.Z` is the Latest release with both files attached; the report links both repositories' releases and names the tagged commit.
- Before marking a change Verified, check acceptance evidence, current-contract coverage and internal links. Archive a completed spec/plan only after recording where its valid intent, constraints and verification limits are retained. Do not archive unfinished or unclear work based on date alone.
- Write commit subjects and bodies in English, including squash and merge commit messages. Use an imperative Conventional Commit subject such as `fix(macos): preserve the active panel on relaunch` or `fix(assets): remove export scripts that block asset restoration`. Apply this to PokeAIlday and PokeAllDay-assets. Write PR titles and descriptions in English using the target repository's PR template. Author new and revised PR templates in English, including headings, instructions, placeholders, and checklist items.
- Review `git diff` and `git diff --check` before handoff. Keep commits focused and describe the result, checks, and remaining risks.
- For deployment, preserve the documented unsigned/unnotarized DMG boundary; never imply it is publicly distributable until signed and notarized.
