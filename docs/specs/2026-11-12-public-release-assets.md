# Change spec: public distribution assets

- Status: Implementing
- Approval: November 12, 2026 owner decision to exclude and replace assets with unverified redistribution rights in public source and DMG.
- Current contract: [private repository preflight](../operations/private-repository-preflight.md)
- Plan: [publication follow-ups](../plans/2026-11-04-prepublication-follow-ups.md)

## Change and acceptance

- Generate a separate, history-free source snapshot with original project artwork for app and web. Preserve loader filenames, gameplay data, save formats and offline operation. Retain the app-authored battle animation catalog and licensed fonts and dependencies.
- Exclude imported artwork, animation and audio payloads and ROM reference tooling from the public snapshot. Public builds use the app's authored presentation where original motion data is unavailable. The private artwork reference tests remain available in the private development checkout.
- Verify the public source assets and the app bundle before making a local preview DMG. Install and verify the Developer ID signed, notarized release DMG before repository visibility changes or release publication.

## Constraints

The preview uses the Debug development save cipher. The official release continues to require the owner build tooling and existing save key. The original project code license and retained third-party notices describe their respective scope. Review names, branding and third-party catalog terms separately before publication.
