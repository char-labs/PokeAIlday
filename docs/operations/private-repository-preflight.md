# Private repository publication preparation

The owner approved publication, and `char-labs/PokeAIlday` became public on
2026-12-28. This page keeps the preparation record and the owner build steps.
The `private-assets` repository stays private. See
[GitHub repository settings](github-repository-settings.md) for the current rules.

Track pending actions in the [publication/deployment follow-up checklist](../plans/2026-11-04-prepublication-follow-ups.md).

## Source and history hygiene

- Personal absolute workspace paths are replaced with portable placeholders.
- macOS app, framework and Keychain service identifiers use `com.pokeailday.macos`.
- The previous developer-specific identifier is removed from rewritten source history.
- Author email history is intentionally retained by owner decision.
- Rewriting history changes commit IDs. Coordinate existing clones and use
  force-with-lease against the reviewed remote tip, never an unguarded force push.
- Original refs and uncommitted work have local recovery copies outside the repository.
  Do not upload those backups: they intentionally retain pre-cleanup history.

## macOS identifier compatibility

The bundle ID and Keychain service change gives the app a new identity. Existing
preferences and credentials under the previous identity are not deleted, but the
new build does not automatically read them. Export/back up local-only saves before
switching builds, and sign in again for server-backed saves. Do not claim seamless
in-place migration or silently delete the previous application's stored data.

For this pre-deployment stage, keep the old app closed and export its preferences
to a private location outside the repository before first launch of the new ID:

```sh
defaults export "<previous-bundle-id>" "<private-backup-file>.plist"
```

This is an owner-run backup command, not an automatic migration. Do not import a
whole old preference domain over an already-used new domain: that can overwrite
newer saves and stale sync/version metadata. If local-only progress must be moved,
use a separately reviewed selective migration of `trainer-game`; credentials should
be re-established by sign-in. With no deployed API there is no server recovery path
to rely on yet. No local preferences or Keychain entries were read, migrated or
deleted during this preparation.

## Local build inputs

- Use `make macos-test` or the Debug build in the
  [developer onboarding](../guides/developer-onboarding.md) with a fresh clone. The tracked [Xcode settings](../../apps/macos/Projects/App/Config/Analytics.xcconfig)
  leave analytics tokens empty, and the [server example](../../.env.example)
  contains local development values.
- Owner DMG builds use the ignored `apps/macos/scripts/local-save-key.swift`
  and generated app sources. Keep the existing key for builds expected to read
  owner-sealed saves. App-embedded save keys deter casual editing and are
  extractable from the binary.
- Mixpanel project tokens and Sparkle's verification public key are client
  inputs. Database credentials, OAuth client secrets, the battle seed encryption
  key, Sparkle signing private keys belong in
  a secret store or Keychain. Keep them out of the app and DMG.

## Internal artwork checkout

The internal source checkout pins the original artwork in the private
`private-assets` submodule. With access to that repository, run:

```sh
git submodule update --init private-assets
make private-assets
```

This restores the original resource paths for direct Tuist and Next.js builds.
The root web and macOS build commands also restore the files. Run it again
after pulling a new submodule commit: a copy that matches an earlier committed
version of the same path is replaced with the pinned one. Any other differing
file, such as fresh export output, stops the restore; move it aside first.
Local edits to the asset repository's `CONTRIBUTING.md` and `.github/` do not
block the restore.

## Developer ID signing and notarization

### Account holder setup

1. On the Mac that will build the DMG, sign in to Xcode with an Apple Account
   on the enrolled Apple Developer team. In **Xcode → Settings → Accounts →
   team → Manage Certificates → +**, create a **Developer ID Application**
   identity. If the team already has an identity for this Mac, use that
   certificate and its matching private key in the login Keychain. Verify that
   `security find-identity -v -p codesigning` lists the identity.
2. Find the Team ID in Apple Developer membership details and generate an
   app-specific password at [Apple Account](https://account.apple.com/).
3. Run `xcrun notarytool store-credentials pokeailday` and enter the developer
   Apple Account, Team ID, and app-specific password in the interactive prompts.
   Check the profile with `xcrun notarytool history --keychain-profile pokeailday`.
   Keep the password and private key in the Keychain.

See [Developer ID certificates](https://developer.apple.com/help/account/certificates/create-developer-id-certificates)
and [Apple's notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow).

### Build and verify the replacement

Use the exact Developer ID Application identity shown by the Keychain.

```sh
POKEAILDAY_DEVELOPER_ID='Developer ID Application: NAME (TEAMID)' \
POKEAILDAY_NOTARY_PROFILE=pokeailday \
zsh apps/macos/scripts/build-dmg.sh
```

The output is `apps/macos/build/PokeAIlday.dmg`. Verify the stapled ticket with
`xcrun stapler validate` and the mounted `PokeAIlday.app` with
`codesign --verify --deep --strict` and `spctl --assess --type execute --verbose=4`.
Test a browser-downloaded copy in a clean macOS user profile with quarantine
intact. Copy the app to Applications and confirm that it opens with normal
Gatekeeper settings. Use a disposable save profile.

Generate SHA-256 after stapling. Replace the DMG and checksum on
[`PokeAIlday-downloads` v0.1.0](https://github.com/char-labs/PokeAIlday-downloads/releases/tag/v0.1.0)
only after those checks pass. Use the new asset filename in the web download
configuration if it changes, and verify the public link and checksum without
GitHub authentication. The internal release is a separate target.

## Public source snapshot and DMG preview

From the private checkout, export into a new directory:

```sh
python3 scripts/export-public-source.py export output/v0.1.0-public-source
cd output/v0.1.0-public-source
python3 scripts/export-public-source.py verify .
apps/macos/scripts/build-dmg.sh --public-preview
```

The export uses Git's tracked and non-ignored working-tree file list and has no
Git history or private submodule dependency. It writes original pixel assets,
retains the authored animation
catalog and licensed font files, and omits the imported artwork and ROM
reference tooling. Review the exact exported file list and scan the snapshot
before making the initial commit in a clean public repository. The existing
private repository history still contains excluded media.

The preview is a Debug DMG and uses the development save key. Inspect it in a
separate test profile. Verify packaged resources with
`python3 scripts/export-public-source.py verify . --app /path/to/PokeAIlday.app`.

## Secret scanning

Gitleaks 8.30.1 was obtained from its official release and its SHA-256 verified.
Run `gitleaks git . --log-opts=--all --redact=100` and scan current source before
publication. The repository config extends the default rules and exempts only the
exact public deterministic AES vector in the exact test-profile file. A different
value in that file must still be detected. Never exempt an entire configuration
directory or silence a genuine production credential.

## Deployment verification

Production requires a separately generated 256-bit `BATTLE_SEED_ENCRYPTION_KEY`
from the deployment secret store, with no default. Do not activate the test profile
in deployment. Source settings and documentation can be checked locally; whether
the deployed value is unique must be checked by the deployment owner without
printing or copying it. Git history cleanup never substitutes for rotating a real
leaked credential.

## GitHub-side checks

The connected GitHub account confirmed private visibility and returned no issues
or pull requests during this preparation. This is not a complete review of remote
assets: the available workflow lookup is PR-only, and the local CLI could not
access this private repository. Review all Actions logs/artifacts, releases/assets,
and retained historical links with an authorized account before changing visibility.
Rewriting branches does not guarantee removal of cached commit pages or old logs.
Do not delete remote artifacts or change visibility without owner authorization.

## Publication check — 2026-12-28

- Gitleaks 8.30.1 scanned all 1,302 commits, the current source, the
  `private-assets` history, 491 Actions run logs, and the issues, pull request
  comments and release notes. Every finding was a reviewed false positive. The
  real local save key, analytics token and GitHub App client ID are absent from
  the history.
- GitHub still serves 112 pre-rewrite commits by SHA. They contain first-generation
  reference artwork. The owner accepted this and published the existing repository
  instead of a history-free export. No second-generation artwork was found in them.
- Redistribution rights for the imported artwork, text and data remain unresolved;
  see the [third-party notices](../../THIRD_PARTY_NOTICES.md).

## Review status — 2026-11-04

- License/documentation commit `a5fa998` is present locally and on `origin/main`.
  Root MIT scope, package metadata and third-party exceptions are consistent.
- `THIRD_PARTY_NOTICES.md` explicitly leaves the original Pokémon sprite pack's
  upstream revision/redistribution permissions unresolved. Notices do not close
  that issue; retain it as a pre-publication asset-distribution decision. The
  current DMG packaging script also does not copy root/third-party notices into
  the distributable; address notice packaging before distributing binaries.
- Remote Actions/release inspection is deferred by the owner, not verified.
- The owner confirmed there is no API deployment yet. Production-key/profile
  verification is not applicable now and remains a first-deployment gate.
- After identifier cleanup, `make macos-test` passed across PetDomain,
  TokenUsageTracking and PetPresentation, and the PokeAIlday app built successfully.
  The app/pet window was not launched. Interactive migration remains unverified.
- `make api-test` passed all 73 tests after the required production-key setting
  was added, confirming the test profile still supplies its isolated test vector.
