# GitHub Account and Game Save Sync Implementation Plan

**Status:** Implemented; API and macOS builds plus OpenAPI lint passed. Tests and app launch were not run.

**Goal:** Let macOS users sign in with GitHub and continue the same game save on multiple PCs.

**Architecture:** Spring Boot owns OAuth code exchange, device sessions, and versioned JSON game saves in PostgreSQL. The macOS app stores its session in Keychain and keeps a local save plus pending sync state. The API contract remains the shared boundary.

**Tech Stack:** Kotlin/JVM 25, Spring Boot, Spring Modulith, PostgreSQL/Flyway, jOOQ queries and JPA command persistence, Swift 6, SwiftUI, Keychain.

**Spec:** `../specs/2026-11-03-github-account-game-save-sync-design.md`

## Tasks

1. Add OpenAPI endpoints/schemas for OAuth, device sessions, and versioned save sync; lint contract.
2. Add identity and gamesync modules, Flyway schema, OAuth client, hashed device sessions, and a jOOQ-backed versioned save adapter.
3. Add macOS auth callback handling, Keychain credential store, sync client, local-first retry queue, and conflict choice state.
4. Update architecture, privacy, API, and operations docs; run compile, contract, and repository-layout verification.

## Safety and compatibility

- Never embed GitHub client secrets in the macOS app.
- Never delete local state before confirmed server persistence.
- Use account ownership from authenticated principal; never trust a client-supplied user id.
- Enforce payload size and schema version; reject unsupported save versions without overwriting.
- Device session tokens are hashed, expire after 30 days, and can be rotated or revoked per device.
