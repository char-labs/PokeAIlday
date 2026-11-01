# Local Token Usage Tracking Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Read Claude Code and Codex CLI token totals locally and show them in the pet window.

**Architecture:** Keep token values in `PetDomain`, parse JSONL under a dedicated infrastructure target, and compose a 30-second observable refresh loop in the app target. The SwiftUI presentation receives only the domain snapshot.

**Tech Stack:** Swift 6.4, Foundation, SwiftUI, Swift Testing, Tuist.

**Spec:** `docs/superpowers/specs/2026-10-31-local-token-usage-design.md`

## Global Constraints

- Scan only `~/.claude/projects` and `~/.codex/sessions`.
- Keep no prompt, response, source-code, or transcript text.
- Ignore malformed/inaccessible log input rather than failing the app.
- Refresh no more than once every 30 seconds.

## Review Focus

- Claude cache token fields must be counted only when numeric.
- Codex must use per-record `total_tokens`, not cumulative turn/thread totals.
- A missing provider directory must yield zero instead of an app failure.
- The UI must render zero before the first successful scan.
- The scanner must not include Claude plugin test fixtures or history logs.

---

### Task 1: Provider-neutral token snapshot

**Files:**
- Modify: `Projects/Domains/Pet/Domain/Sources/PetProfile.swift`
- Create: `Projects/Domains/Pet/Domain/Sources/TokenUsageSnapshot.swift`
- Create: `Projects/Domains/Pet/Domain/Tests/TokenUsageSnapshotTests.swift`

- [ ] Write a failing test that asserts the snapshot total combines Claude and Codex values.
- [ ] Run the PetDomain tests and observe the missing-type failure.
- [ ] Implement the smallest immutable snapshot type and its `totalTokens` computed value.
- [ ] Run the PetDomain tests and confirm they pass.

### Task 2: Local JSONL scanner

**Files:**
- Create: `Projects/Platform/TokenUsageTracking/Project.swift`
- Create: `Projects/Platform/TokenUsageTracking/Sources/LocalTokenUsageReader.swift`
- Create: `Projects/Platform/TokenUsageTracking/Tests/LocalTokenUsageReaderTests.swift`

- [ ] Write failing fixture tests for a Claude assistant usage record, a Codex token usage record, and an unknown record.
- [ ] Run the tracking tests and observe the missing-module failure.
- [ ] Implement a reader that parses numeric usage fields only and recursively scans injected roots.
- [ ] Run the tracking tests and confirm they pass.

### Task 3: App composition and display

**Files:**
- Modify: `Projects/App/Project.swift`
- Create: `Projects/App/Sources/TokenUsageStore.swift`
- Modify: `Projects/App/Sources/PokePetApp.swift`
- Modify: `Projects/Domains/Pet/Presentation/Sources/PetView.swift`

- [ ] Add the infrastructure dependency to the app target.
- [ ] Implement a main-actor store that refreshes on launch and every 30 seconds.
- [ ] Pass the snapshot into the existing pet view and display Claude and Codex totals.
- [ ] Build the PokePet scheme and run the full domain/tracking test suite.
