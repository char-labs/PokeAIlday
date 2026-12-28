# PokeAIlday

PokeAIlday is an unofficial, non-commercial macOS Pokémon fan pet that dances and grows with confirmed Claude Code and Codex work. It is a monorepo containing the local-first macOS app,
its static website, and optional online services under development.

The macOS app reads Claude Code and Codex turn events and token counts locally. Tokens associated with a confirmed turn contribute to XP, including its final usage recorded shortly after completion. Opening Claude Desktop, ChatGPT, or Codex leaves the pet idle. Prompt and response content stays private.

## Local play and optional online services

The app starts without an API or database. A PokeAIlday server outage leaves local progression, encounters, battles, saves, restores and nearby play available. The existing GitHub profile pet publishes directly through GitHub and still needs GitHub connectivity. See [local rules and limitations](docs/domain/local-single-player.md).

Online services are in development and have not been released. The default app build omits the cloud account window. A configured development build can sign in with GitHub. Uploading game data requires separate permission on each Mac. If two Macs progress independently, the app backs up both saves and asks which adventure to continue. It never adds their progress together.

The optional web dashboard can store README layout preferences. The editor previews and copies markup without writing to GitHub. Online results need server confirmation. Online trades are disabled by default pending item and evolution checks.

See [the responsibility decision](docs/adr/0002-local-game-and-online-services.md), [the active specification](docs/specs/2026-12-23-offline-first-services.md) and [the local ARM setup](infra/arm/README.md). The [original local-only design](docs/archive/specs/2026-11-06-local-single-player-v010.md) documents the v0.1.0 baseline.

## Game controls

Click the pet to open its pixel-styled game panel. Use arrow keys or 1–6 to
select, Enter/Space to confirm, and Esc/B to go back. M opens the menu;
Command+1–6 jumps to a game screen. The title-bar **?** button opens keyboard help.
See the [macOS controls guide](docs/guides/macos-controls.md) for screen-specific
shortcuts, safety behavior, and the remaining manual verification checklist.

## Progression behavior

Pet progression state is stored locally. A pending evolution is restored after
relaunch. Choosing **Not now** keeps the current species and skips repeated
evolution prompts for the rest of the recovered level-up batch; the next new
level-up batch offers the evolution again. A declined evolution does not grant
the evolved species' level-up move.

The current domain rule set includes the requested example: Charmeleon can
evolve into Charizard at level 36, and accepting that evolution learns Wing
Attack. CLI growth uses an increasing token cost per XP (`1,000 × level² / 25`, starting at level 5), with no daily CLI cap.

## Repository structure

- `apps/macos`: Swift/Tuist desktop app.
- `apps/web`: static landing page and README template editor.
- `services/api`: Kotlin/JVM 25 Spring Modulith API.
- `packages/api-contracts`: OpenAPI source.
- `database/migrations`: Flyway SQL migrations.
- `infra/arm`: Local ARM server and recovery checks.
- `docs`: architecture, product, domain, and operations documentation.

## Development

새로 합류한 개발자는 [온보딩 안내](docs/guides/developer-onboarding.md)에서 제품과 현재 구현 범위, 개발 시작 방법을 확인할 수 있습니다.

Copy `.env.example` to `.env` before starting the local PostgreSQL service.

```zsh
pnpm install
docker compose up -d postgres
pnpm verify:workspace
```

Run each application independently:

```zsh
make web-build
make contract-lint
make api-test
./services/api/gradlew -p services/api bootRun --args='--spring.profiles.active=local'
curl http://localhost:8080/actuator/health/readiness
```

`make help` lists the root orchestration commands. Each target delegates to
the native tool for its ecosystem; direct pnpm, Gradle, Tuist, and Xcode
commands remain supported.

Agent workflow and optional local Git hooks are documented in
[`docs/operations/agent-development-harness.md`](docs/operations/agent-development-harness.md).
Run `make harness-setup` to enable the non-mutating pre-commit checks in this
checkout. Run the targeted Make checks locally before pushing; there is no CI.

The owner's agent harness (rules, skills and the `ui-qa` agent for Claude Code
and Codex) lives outside the repository in the Obsidian vault folder
`PokeAIlday/`. To sync it on a machine:

1. Sync the Obsidian vault (Obsidian Sync) so `PokeAIlday/` is present.
2. Run `make harness-sync` (or `make claude-setup` to also link shared skills).
   If the vault is not at `~/Documents/Obsidian Vault`, the script looks it up in
   Obsidian's vault list; otherwise set
   `POKEAILDAY_HARNESS_VAULT=/path/to/PokeAIlday`.
3. Rerun `make harness-sync` after editing or adding rules, skills or agents.

Without the vault the command prints one line and does nothing.

If macOS tools are pointed at Command Line Tools instead of the installed
Xcode app, run Make targets as-is: the repository defaults `DEVELOPER_DIR` to
`/Applications/Xcode.app/Contents/Developer` without changing global
`xcode-select` state.

## Tests

```zsh
cd apps/macos
tuist generate --no-open
xcodebuild -workspace PokeAIlday.xcworkspace -scheme PokeAIlday -destination 'platform=macOS' build
xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetDomain -destination 'platform=macOS' test
```

A fresh clone can build and test the Debug app without owner tooling or keys.
The Debug save cipher is a public development key. Use a test save when running
the Debug app alongside a build that seals saves with the owner's key.

To package an owner build locally, run `./scripts/build-dmg.sh` from
`apps/macos` with the owner-provided, ignored `scripts/local-save-key.swift`.
See the [private repository preflight](docs/operations/private-repository-preflight.md)
for configuration and publication requirements.

The generated `apps/macos/build/PokeAIlday.dmg` uses ad-hoc signing by default.
For a notarized distribution build, install a Developer ID Application
identity and store Apple notarization credentials with
`xcrun notarytool store-credentials pokeailday`. Set
`POKEAILDAY_DEVELOPER_ID` to the full certificate identity and
`POKEAILDAY_NOTARY_PROFILE` to the Keychain profile name before running the
same script. The script signs the app and DMG, submits the DMG to Apple, and
validates the stapled notarization ticket.

The [public source export and preview DMG procedure](docs/operations/private-repository-preflight.md#public-source-snapshot-and-dmg-preview)
uses original replacement artwork in the macOS app and web preview.

## Development DMG

See [the documentation index](docs/README.md) for the platform design and
operational constraints. Local ARM setup is in
[infra/arm](infra/arm/README.md).

## License

Original project code is available under the [MIT License](LICENSE), which
permits commercial reuse. The project's unofficial, non-commercial fan-project
operation does not restrict that code license.

Pokémon artwork, imported data, names, trademarks, fonts and other third-party
materials are excluded from the project's MIT grant and retain their respective
rights and terms. See [third-party notices](THIRD_PARTY_NOTICES.md) for provenance,
upstream licenses and unresolved sprite permissions. No Pokémon asset or
trademark permission is granted by the MIT license.

Assets without an explicit file- or directory-specific license notice have no
documented reuse license in this repository. Missing copyright or licensing
information means that information is unknown; it does not mean an asset is
public domain or free to redistribute. See the [asset licensing policy](THIRD_PARTY_NOTICES.md#asset-licensing-status)
before copying assets from the repository, website or app bundle.
