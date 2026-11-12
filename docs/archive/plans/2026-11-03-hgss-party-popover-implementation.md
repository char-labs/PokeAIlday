> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/guides/macos-controls.md](../../guides/macos-controls.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# HGSS Party Popover Implementation Plan

> **For agentic workers:** Implement this plan natively in the current workspace. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace nested management popovers with one HGSS inspired game popover that manages a six Pokémon party and representative pet.

**Architecture:** `PetView` owns a popover destination enum and selection state. Reusable private SwiftUI views render party cards and section content. `TokenUsageViewState` keeps `chooseActive` and roster release as the only game mutations, so local save and server synchronization remain unchanged.

**Tech Stack:** Swift 6, SwiftUI, AppKit, existing PetDomain models.

**Spec:** `../../specs/2026-11-03-hgss-party-popover-design.md`

## Global Constraints

- Keep the desktop surface to the pet sprite; manage game state inside a single popover.
- Use a fixed 512×384pt canvas, the 2× integer scale of one 256×192 Nintendo DS screen.
- Render original UI with SwiftUI and existing sprites; do not copy HGSS assets.
- Do not launch the macOS app.
- Use `rosterMaximumPokemonCount` for every party-capacity display.

## Review Focus

- A roster with fewer than six Pokémon renders empty slots without allowing a nonexistent selection.
- The active Pokémon has a clear noninteractive representative state.
- A selected nonactive Pokémon becomes active through the existing store command.
- A pending capture can be released without leaving the party destination.
- Closing the popover cancels temporary selection but never mutates game state.

### Task 1: Create the single-popover navigation shell

**Files:**
- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/PetView.swift`

**Interfaces:**
- Produces: `PopoverDestination` state and one `statusContent` switch for all management sections.

- [x] Replace nested badge, store, and bag popovers with destination buttons that switch the main popover content.
- [x] Add a compact header with destination controls and an explicit close action.
- [x] Verify with an Xcode build without launching the app.

### Task 2: Render the HGSS party grid and representative selection

**Files:**
- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/PetView.swift`

**Interfaces:**
- Consumes: `TokenUsageViewState.game`, `rosterMaximumPokemonCount`, and `chooseActive(_:)`.
- Produces: a six-slot `partyContent` grid and selected-card action area.

- [x] Add a 2 by 3 card grid with sprite, level, HP bar, status, active marker, and empty slots.
- [x] Add selected-card state and “대표 펫으로 설정” action, disabled during battle and for the active Pokémon.
- [x] Verify with an Xcode build without launching the app.

### Task 3: Integrate roster capacity resolution into party content

**Files:**
- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/PetView.swift`

**Interfaces:**
- Consumes: `pendingCapturedPokemon`, `requiresRosterCapacityResolution(maximumPokemonCount:)`, and `resolveRosterRelease(releasing:)`.

- [x] Render the pending-capture card beside normal slots and make release actions available in the same party destination.
- [x] Retain the destructive confirmation dialog before the existing release command.
- [x] Update the behavior spec and run `git diff --check` plus an Xcode build without launching the app.
