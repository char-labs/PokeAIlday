# PokePet Bootstrap Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a native macOS desktop-pet starter app and a repeatable development DMG package.

**Architecture:** Tuist generates focused App, PetDomain, PetPresentation, and DesktopPetWindow targets. The app composes a tiny `PetProfile` model into an AppKit-backed transparent SwiftUI panel. A shell script archives the generated scheme and writes a development DMG.

**Tech Stack:** Swift 6.4, SwiftUI, AppKit, Swift Testing, Tuist 4.214.1, `xcodebuild`, `hdiutil`.

**Spec:** `docs/superpowers/specs/2026-10-31-pokepet-bootstrap-design.md`

## Global Constraints

- macOS-only; no administrator privileges.
- Do not fetch, bundle, or modify third-party Pokémon/PokéRogue assets.
- Keep user-supplied art beneath `Sources/PokePet/Resources/Assets`.
- The DMG is for local development and is unsigned and unnotarized.

## Review Focus

- Running without a supplied sprite must show the built-in placeholder instead of failing.
- The bundle must include `Info.plist` and the release executable at the expected macOS locations.
- The packaging script must replace only this project’s `build/` output.
- The panel must remain transparent and non-activating, rather than becoming a normal main window.
- Tests must cover the initial display state independently of AppKit rendering.

---

### Task 1: Package metadata and pet-state model

**Files:**
- Create: `Package.swift`
- Create: `Sources/PokePet/PetState.swift`
- Create: `Tests/PokePetTests/PetStateTests.swift`

**Interfaces:**
- Produces: `struct PetState { let speciesName: String; let level: Int; let experience: Int }`

- [ ] Write a failing test asserting the starter state is `Pikachu`, level `5`, and `0` experience.
- [ ] Generate the Tuist workspace and run the PetDomain tests to confirm the missing-type failure.
- [ ] Implement the smallest `PetProfile.starter` declaration that passes the test.
- [ ] Run the PetDomain test scheme and confirm the suite passes.

### Task 2: Transparent desktop pet shell

**Files:**
- Create: `Projects/App/Sources/PokePetApp.swift`
- Create: `Projects/Domains/Pet/Presentation/Sources/PetView.swift`
- Create: `Projects/Platform/DesktopPetWindow/Sources/FloatingPetPanel.swift`
- Create: `Projects/App/Resources/Assets/.gitkeep`

**Interfaces:**
- Consumes: `PetState.starter`.
- Produces: an AppKit floating panel hosting `PetView(state:)`.

- [ ] Implement a borderless transparent panel that does not activate the app.
- [ ] Render the starter name and level with a simple pixel-style placeholder.
- [ ] Run `swift build` and launch the debug executable for a manual visual check.

### Task 3: Development DMG packaging

**Files:**
- Create: `scripts/build-dmg.sh`
- Create: `README.md`

**Interfaces:**
- Produces: `build/PokePet.dmg` containing `PokePet.app` and an Applications shortcut.

- [ ] Implement a script that builds release, creates an app bundle with `Info.plist`, and creates a compressed DMG.
- [ ] Run `scripts/build-dmg.sh` and inspect the DMG contents with `hdiutil`.
- [ ] Document local run, test, and DMG commands plus the unsigned-development limitation.

