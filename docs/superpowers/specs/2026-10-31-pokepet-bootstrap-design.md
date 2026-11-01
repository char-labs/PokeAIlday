# PokePet Bootstrap Design

## Intent

Create a local macOS development foundation for an unofficial, non-commercial
Pokémon fan desktop pet. The first release will use only Generation 1 Pokémon
art supplied later by the project owner. The foundation must build a native app
and produce a development DMG without bundling any third-party Pokémon assets.

## Goals

- A native SwiftUI/AppKit macOS app with a small transparent desktop-pet window.
- A clearly isolated asset directory for future user-supplied sprites.
- A repeatable local script that bundles the app and creates a DMG.
- A unit-tested presentation model that exposes the initial pet state.

## Non-goals

- Downloading, bundling, or altering PokéRogue or Pokémon assets.
- Claude/GPT token ingestion, progression rules, evolution, combat, signing,
  notarization, or public hosting.

## Approach

Use Tuist-generated Xcode projects. Keep the first slice small but separate the
app composition root, Pet domain, Pet presentation, and AppKit window platform
module. SwiftUI provides the pet view; AppKit configures the floating transparent panel.

## Constraints

- Directory: `<workspace>/PokePet`.
- macOS-only, Swift 6.4, Xcode 27.2, and Tuist 4.214.1.
- Use placeholder art only; future assets live under `Sources/PokePet/Resources/Assets`.
- The app ships as a direct-download development DMG, not a signed/notarized release.
- The app must not request elevated privileges.

