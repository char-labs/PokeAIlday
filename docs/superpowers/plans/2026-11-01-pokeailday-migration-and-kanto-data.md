# pokeAIlday Migration and Kanto Data Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Move the macOS token-pet app into `~/ybcha/pokeAIlday`, rename it, and add a standalone Gen 1 species catalog plus a constrained sprite subset.

**Architecture:** The new repository receives a clean copy of tracked PokePet source, excluding build products, generated files, and Git history. `PetDomain` owns independent Gen 1 dex/evolution data; the app target includes only selected numbered sprite PNG/JSON pairs. No PokeRogue code, data, UI, documentation, or branding is copied.

**Tech Stack:** Swift 6, SwiftUI, AppKit, Tuist, Swift Testing.

**Spec:** User-approved migration direction in this conversation.

## Global Constraints

- Work only in `<workspace>/pokeAIlday`; preserve `<workspace>/PokePet` unchanged.
- User-facing product name: `pokeAIlday`; target/product name: `PokeAIlday`; bundle id: `com.pokeailday.macos`.
- Never copy PokeRogue source code, documentation, licenses, UI images, game data, manifests, or brand references.
- Copy only `images/pokemon/1...151` PNGs and matching frame-metadata JSON files into the app resource target.
- Define Gen 1 catalog data independently in `PetDomain`; it must not import or cite PokeRogue.
- Keep an app-local `ASSET_SOURCES.md` stating source path and exact copied-file pattern.
- Target macOS 14+ and retain universal Apple Silicon/Intel development-DMG support.

## Review Focus

- Missing or duplicate dex numbers fail catalog validation tests.
- A Gen 2+ sprite, UI asset, or PokeRogue project file never enters the app target.
- Existing Claude/Codex token parsing tests remain green after migration.
- Renamed Tuist product, scheme, and DMG build from the new repository.
- Missing optional sprite data must not crash the app.

---

### Task 1: Migrate and rename the application

**Files:** Copy tracked source/configuration from `<workspace>/PokePet`; modify `Workspace.swift`, `Projects/App/Project.swift`, `Projects/App/Sources/PokePetApp.swift`, `scripts/build-dmg.sh`, and `README.md`.

**Interfaces:** Produces `PokeAIlday` app product and `com.pokeailday.macos` bundle identifier.

- [ ] Write a migration checklist test command that verifies the target has no `.git` clone, `build`, `Derived`, or generated Xcode files copied from PokePet.
- [ ] Copy only tracked project source/configuration into the empty target repository; leave PokePet unchanged.
- [ ] Rename app product identity and development-DMG path consistently.
- [ ] Run `tuist generate --no-open && xcodebuild -workspace PokeAIlday.xcworkspace -scheme PokeAIlday -destination 'platform=macOS,arch=arm64' build`; expect success.
- [ ] Run `PetDomain` and `TokenUsageTracking` schemes; expect all existing tests pass.
- [ ] Commit: `chore: migrate app to pokeAIlday`.

### Task 2: Add independent Gen 1 species catalog

**Files:** Create `Projects/Domains/Pet/Domain/Sources/KantoSpecies.swift` and `Projects/Domains/Pet/Domain/Tests/KantoSpeciesTests.swift`; modify `PetProgression.swift`.

**Interfaces:** Produces `KantoSpecies.catalog`, `KantoSpecies.species(dexNumber:)`, and evolution lookup data for dex 1...151.

- [ ] Write failing tests for exactly 151 unique entries, dex range 1...151, Bulbasaur/Charmander/Charmeleon/Charizard/Mew dex lookup, and Charmeleon→Charizard at level 36.
- [ ] Run PetDomain tests; expect failure because `KantoSpecies` does not exist.
- [ ] Implement static independent catalog data and refactor the existing Charmeleon sample rule to read from it; do not copy an upstream data file.
- [ ] Run PetDomain tests; expect catalog and progression tests pass.
- [ ] Commit: `feat: add Kanto species catalog`.

### Task 3: Add selected Gen 1 sprite resources and provenance

**Files:** Create `Projects/App/Resources/PokemonSprites/` and `Projects/App/Resources/ASSET_SOURCES.md`; modify `Projects/App/Project.swift` only if needed.

**Interfaces:** Consumes only `<workspace>/pokerogue-assets-beta/images/pokemon/{1...151}.{png,json}`; produces 151 PNG/JSON resource pairs.

- [ ] Validate every decimal dex number 1...151 has exactly one PNG and one JSON and that no suffix/form/UI filename is included.
- [ ] Copy only validated PNG/JSON pairs; never copy root files, licences, REUSE metadata, game data, or UI assets.
- [ ] Add `ASSET_SOURCES.md` with source directory, allowed filename pattern, copy date, and exclusion statement.
- [ ] Verify exactly 302 copied files, generate Tuist workspace, and build `PokeAIlday`; expect success.
- [ ] Commit: `feat: add Gen 1 sprite resources`.

### Task 4: Verify renamed development DMG

**Files:** Modify `README.md`; verify `scripts/build-dmg.sh`.

**Interfaces:** Produces `build/pokeAIlday.dmg` and accurate local build instructions.

- [ ] Update README product name, commands, and DMG filename while retaining unsigned/unnotarized warning.
- [ ] Run PetDomain tests, TokenUsageTracking tests, `scripts/build-dmg.sh`, and `git diff --check`; expect all pass and `build/pokeAIlday.dmg` exists.
- [ ] Commit: `docs: document pokeAIlday development build`.

## Self-Review

- Covers migration, rename, catalog, constrained asset import, provenance, and build verification.
- Catalog tests own dex integrity; resource validation owns source-scope integrity; preserved parser tests own regression coverage.
- Does not implement token-to-XP conversion because its rate and level curve are not specified.
