> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/progression.md](../../domain/progression.md), [docs/domain/local-single-player.md](../../domain/local-single-player.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Agent Activity Pet Animation Implementation Plan

> Follow the associated design and keep this checklist current while implementing.

**Goal:** Animate the floating pet for recent supported coding-agent token activity.

**Architecture:** Extend the local reader with an incremental observation, let the app store own a short-lived activity window, and pass only a boolean into PetPresentation. The view builds its effects from the resting sprite and SwiftUI shapes.

**Tech Stack:** Swift 6.4, Foundation, SwiftUI, Swift Testing, Tuist.

**Spec:** `docs/archive/specs/2026-11-03-agent-activity-pet-animation-design.md`

## Global Constraints

- Do not collect, persist, display, or upload transcript content.
- Initial historical scans do not activate the animation.
- Use no newly downloaded or generated Pokémon art.
- Honor the macOS Reduce Motion preference.

## Review Focus

- An appended valid record activates the pet without replaying old records.
- A baseline scan, malformed record, and zero-token record do not activate it.
- Nested Claude/Codex sessions still contribute activity.
- Activity expires after its grace interval without a new observation.
- A static fallback remains usable for any unreviewed sprite atlas.

### Task 1: Incremental usage observation

**Files:**
- Modify: `apps/macos/Projects/Platform/TokenUsageTracking/Sources/LocalTokenUsageReader.swift`
- Modify: `apps/macos/Projects/Platform/TokenUsageTracking/Tests/LocalTokenUsageReaderTests.swift`

- [x] Write a failing test for appended valid usage and one for a zero-token or malformed append.
- [x] Implement `readObservation()` to return the snapshot and positive tokens newly parsed in this scan.
- [x] Run `TokenUsageTrackingTests` and confirm the reader remains incremental.

### Task 2: Short-lived activity state

**Files:**
- Modify: `apps/macos/Projects/App/Sources/TokenUsageStore.swift`
- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/PetView.swift`

- [x] Add a failing, pure activity-window testable type in PetPresentation or App composition where target boundaries permit.
- [x] Establish a launch baseline, refresh every two seconds, and expose `isAgentActive` through `TokenUsageViewState`.
- [x] Save game state only when the snapshot changes it.
- [x] Run affected macOS tests.

### Task 3: Accessible resting and activity visuals

**Files:**
- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/PetView.swift`
- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Tests/*`

- [x] Write a failing test for the activity animation state policy where practical.
- [x] Render the existing resting sprite with a bounce, gentle rotation, and primitive activity marks while active.
- [x] Disable repeated motion when Reduce Motion is enabled while retaining an accessible active label.
- [x] Generate the workspace, run the relevant macOS test schemes, and run `git diff --check`.
