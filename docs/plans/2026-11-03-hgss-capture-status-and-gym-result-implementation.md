# HGSS Capture, Status, and Gym Result Implementation Plan

**Goal:** Replace approximate capture with deterministic Generation IV integer capture, add persisted status cures, and award badges from gym results only.

**Architecture:** `PetDomain` owns status state, item eligibility, rational capture arithmetic, and immutable gym result application. `PetPresentation` remains a thin inventory renderer: it exposes cure items through the existing bag without knowing the status policy. Codable decoders supply safe defaults for older local saves.

**Tech Stack:** Swift 6, Swift Testing, SwiftUI, Tuist macOS targets.

**Spec:** `../archive/specs/2026-11-03-hgss-capture-status-and-gym-result-design.md`

## Global Constraints

- Do not launch the macOS app or run UI tests.
- Keep all capture rolls deterministic from the supplied seed and do not claim to reproduce HGSS's original PRNG.
- Keep raw token processing local and preserve old `TrainerGame` JSON.
- Do not add status-inflicting moves or a gym UI/AI in this slice.

## Review Focus

- An old saved `GamePokemon` without a status must decode as healthy.
- A cure item for the wrong status must not consume inventory or advance the wild opponent.
- A guaranteed capture must not depend on seed or four roll values.
- A zero capture value must not divide by zero.
- A gym loss, duplicate result, or out-of-order victory must not change badge tier.

### Task 1: Status and cure-item domain

**Files:**

- Create: `apps/macos/Projects/Domains/Pet/Domain/Sources/BattleStatus.swift`
- Modify: `apps/macos/Projects/Domains/Pet/Domain/Sources/Inventory.swift`
- Modify: `apps/macos/Projects/Domains/Pet/Domain/Sources/StoreCatalog.swift`
- Modify: `apps/macos/Projects/Domains/Pet/Domain/Sources/TrainerGame.swift`
- Test: `apps/macos/Projects/Domains/Pet/Domain/Tests/TrainerGameTests.swift`

- [ ] Write failing tests for status Codable fallback and matching/mismatched cure consumption.
- [ ] Add `BattleStatus`, cure eligibility, six cure items, and HGSS prices.
- [ ] Add `GamePokemon.status` with a legacy decode default and route successful cure use through the existing battle-turn transition.
- [ ] Typecheck domain sources and run the focused domain test target when it can be done without launching the app.
- [ ] Commit the focused slice.

### Task 2: Generation IV capture arithmetic

**Files:**

- Modify: `apps/macos/Projects/Domains/Pet/Domain/Sources/CapturePolicy.swift`
- Modify: `apps/macos/Projects/Domains/Pet/Domain/Sources/TrainerGame.swift`
- Test: `apps/macos/Projects/Domains/Pet/Domain/Tests/TrainerGameTests.swift`

- [ ] Write failing tests for sleep multiplier, zero/guaranteed rate boundaries, and seed-repeatable four UInt16 rolls.
- [ ] Replace Double chance with `modifiedCatchValue`, `shakeThreshold`, and deterministic UInt16 comparisons; retain an explicit display probability only when derived from the same result.
- [ ] Pass the wild Pokémon's persisted status to capture resolution.
- [ ] Typecheck domain sources and run the focused domain test target when allowed.
- [ ] Commit the focused slice.

### Task 3: Gym result adapter

**Files:**

- Create: `apps/macos/Projects/Domains/Pet/Domain/Sources/GymBattleResult.swift`
- Modify: `apps/macos/Projects/Domains/Pet/Domain/Sources/TrainerGame.swift`
- Test: `apps/macos/Projects/Domains/Pet/Domain/Tests/TrainerGameTests.swift`

- [ ] Write a failing test for a result sequence of loss, wrong badge victory, correct victory, and duplicate victory.
- [ ] Replace public direct badge awarding with `applyGymBattleResult(_:) -> Bool`; only a next-badge victory appends an `EarnedGymBadge`.
- [ ] Preserve badge persistence and UI read-model compatibility.
- [ ] Typecheck domain sources and run the focused domain test target when allowed.
- [ ] Commit the focused slice.

### Task 4: Documentation and final verification

**Files:**

- Modify: `docs/domain/battle/hgss-probability-policy.md`
- Modify: `docs/specs/2026-11-03-gym-badge-case-design.md`
- Modify: `docs/PRODUCT_POLICY_BACKLOG.md`

- [ ] Update current/remaining HGSS behavior, cure item scope, and gym result boundary.
- [ ] Run source typecheck/parse, formatting, repository layout checks, `git diff --check`, and available non-app tests.
- [ ] Mark the spec Verified only with fresh acceptance-criteria evidence.
- [ ] Commit and push the completed slice.
