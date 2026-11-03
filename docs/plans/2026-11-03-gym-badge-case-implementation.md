# Gym Badge Case Implementation Plan

**Goal:** Add local gym badges, inventory, a gated Poké Mart, battle bag items, and deterministic capture to the macOS pet.

**Architecture:** `PetDomain` owns ordered badges, consumable stacks, offer policy, capture resolution, and all balance-changing commands. `PetPresentation` renders badge, store, and bag popovers; `TokenUsageStore` persists command mutations locally.

**Tech Stack:** Swift 6, SwiftUI, Swift Testing, Tuist macOS targets.

**Spec:** `../specs/2026-11-03-gym-badge-case-design.md`

## Global Constraints

- Do not launch, build, or run the macOS app or its test targets in this task.
- Do not provide a UI control that awards a badge.
- Preserve local-only token processing and existing `TrainerGame` Codable persistence.
- Keep gym battle implementation out of this slice.

## Review Focus

- A duplicate or out-of-order award cannot advance the badge tier.
- Existing saved games decode with no badges.
- A missing active pet does not show the badge-case entry.
- Locked badges remain distinguishable in accessibility output.

### Task 1: Gym badge domain state

**Files:**

- Modify: `apps/macos/Projects/Domains/Pet/Domain/Sources/TrainerGame.swift`
- Modify: `apps/macos/Projects/Domains/Pet/Domain/Tests/TrainerGameTests.swift`

- [ ] Write a failing Swift Testing case for ordered award, duplicate rejection, and Codable fallback.
- [ ] Implement `GymBadge`, `earnedGymBadges`, `gymBadgeTier`, and the initial badge award command.
- [ ] Do not execute the macOS test target at the user's request.

### Task 2: Badge-case presentation

**Files:**

- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/PetView.swift`

- [ ] Add a status-popover entry and a badge-case popover with two-column earned/locked grid.
- [ ] Use SF Symbols and semantic SwiftUI colors; add accessibility labels.
- [ ] Close the case when the parent status popover closes.

### Task 3: Inventory, store, and capture policy

**Files:**

- Create: `apps/macos/Projects/Domains/Pet/Domain/Sources/Inventory.swift`
- Create: `apps/macos/Projects/Domains/Pet/Domain/Sources/StoreCatalog.swift`
- Create: `apps/macos/Projects/Domains/Pet/Domain/Sources/CapturePolicy.swift`
- Modify: `apps/macos/Projects/Domains/Pet/Domain/Sources/TrainerGame.swift`
- Modify: `apps/macos/Projects/Domains/Pet/Domain/Tests/TrainerGameTests.swift`

- [ ] Add item stacks with migration from legacy ball/potion/ether counters.
- [ ] Enforce AND-gated StoreOffers for badge tier and active pet level.
- [ ] Add turn-consuming recovery items, PP restoration/PP Up, and seed-derived ball capture attempts.
- [ ] Do not execute the macOS test target at the user's request.

### Task 4: Store and battle-bag presentation

**Files:**

- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/PetView.swift`
- Modify: `apps/macos/Projects/App/Sources/TokenUsageStore.swift`

- [ ] Add Store, Bag, and battle bag adapters to the existing popover.
- [ ] Do not expose a PP Up action without a move selection UI.

### Task 5: Documentation and static review

**Files:**

- Modify: `docs/specs/2026-11-03-server-ddd-event-storming-design.md`

- [ ] Clarify that Economy Inventory owns consumable stacks while Collection owns Companions.
- [ ] Add gym badges as the only planned StoreOffer tier source.
- [ ] Run `git diff --check` and repository layout verification only; report macOS checks as skipped.
