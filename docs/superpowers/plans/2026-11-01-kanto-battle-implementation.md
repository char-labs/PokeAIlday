# Kanto Battle Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Build starter selection, XP-only pet display, persisted encounters and a playable battle/capture/economy loop.

**Architecture:** Pure PetDomain owns trainer and battle state. App owns persistence, token reading and notifications. PetPresentation owns starter, encounter, battle and collection UI.

**Tech Stack:** SwiftUI, AppKit, Swift Testing, Tuist.

**Spec:** `docs/superpowers/specs/2026-11-01-gen4-kanto-battle-design.md`

## Global Constraints

- Kanto dex 1–151 only; Generation IV HGSS level evolution baseline.
- Raw token counts never appear in product UI.
- Offline local save; no account service.

## Review Focus

- Existing progression save migrates without losing earned XP.
- Pending encounter survives a restart and cannot duplicate while unresolved.
- PP zero cannot be used; four move cap is enforced.
- Funds and ball counts cannot become negative.
- Denied notification permission leaves the encounter visible in the panel.

---

### Task 1: Starter and experience display

**Files:** `PetDomain/Sources/TrainerGame.swift`, `App/Sources/TokenUsageStore.swift`, `PetPresentation/Sources/PetView.swift`.

- [ ] Add a starter picker test and verify it fails.
- [ ] Implement single choice Bulbasaur, Charmander or Squirtle and save it.
- [ ] Replace token labels with XP progress and verify app build.

### Task 2: Encounter and notification

**Files:** same three files, plus App notification adapter.

- [ ] Test threshold, cooldown, pending persistence and deferred encounter.
- [ ] Implement XP meter and pending encounter generated from the Kanto catalog.
- [ ] Present battle/later in pet UI and request notification permission.

### Task 3: Battle, capture and money

**Files:** `PetDomain/Sources/TrainerGame.swift`, `PetPresentation/Sources/PetView.swift`, domain tests.

- [ ] Test turn, PP, win reward, ball purchase and loss cap.
- [ ] Implement 1v1 four-slot battle and selection UI.
- [ ] Add capture, collection and active pet switching.
- [ ] Run domain and presentation tests and app build.
