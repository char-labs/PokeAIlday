# Public repository and distribution follow-ups

Status: v0.1.0 preparation in progress (2026-11-12)
Owner: PokeAIlday maintainer
Related review: [Private repository preflight](../operations/private-repository-preflight.md)

The owner approved publication and the repository became public on 2026-12-28; see the
[publication check](../operations/private-repository-preflight.md#publication-check--2026-12-28).
This checklist does not authorize a deployment, credential rotation, deletion of remote artifacts or release.

## Before changing repository visibility

- [x] (2026-12-28) Resume the owner-deferred GitHub remote review with an authorized account.
  Inspect all Actions logs/artifacts, releases/assets and retained historical
  links. Gitleaks 8.30.1 scanned the retained logs of all 74 listed executions
  on 2026-11-12 with zero findings. At that scan GitHub listed zero current artifacts and zero releases. The private
  v0.1.0 draft has since been created. Review retained historical links before
  publication.
- [x] On 2026-11-12 the owner approved excluding Pokémon-derived assets with
  unverified redistribution rights from the public-source export. The owner
  later selected the existing artwork for the private v0.1.0 draft DMG.
- [x] Generate the public source and preview DMG with original project artwork
  for pet, party, HUD, battle, menus, items, trainers, app icon and web sprites.
  The manifest contains 865 source assets, including the licensed fonts and the
  authored animation catalog. The export has no Git history and shares no
  PNG or ICNS bytes with the 3,175 tracked reference images.
- [x] Verify the preview disk image by mounting it read-only. The app resource
  hashes, image checksum, ad-hoc app signature and bundled notices passed.
  The arm64 Debug preview is 13,237,889 bytes with SHA-256
  `4a4deaf5f183ad63d237e0d1887babbc91daf2d4b76693ac5954d140dc86dcbc`.
  The exported source passed 332 PetDomain tests and the Korean and English
  static builds contain the replacement sprites.
- [ ] Review the final public refs, third-party catalog terms and branding.
  Create public history from the source export. The private repository's
  history still includes the reference assets, and the private draft DMG contains
  them. Redistribution rights remain unverified. Desktop, party menu and wild
  battle rendering passed in a disposable profile using the draft build.
- [x] Verify a fresh clone ignores owner-only tooling, generated sources,
  local build settings and signing material while allowing safe config examples.
- [x] (2026-12-28) Re-run Gitleaks over all reachable history and current publishable source.
  Review any new findings individually; keep the deterministic test-vector
  exception narrowly scoped. Rotate any real exposed credentials before cleanup.
  On 2026-11-12, Gitleaks 8.30.1 scanned 208 commits and the candidate working
  tree. Each scan flagged the same two QA token-test counts, reviewed as false
  positives. A second pre-push scan of 208 commits and the current working tree
  found the same two QA counts. Rerun against the actual public refs.
- [x] (2026-12-28) Confirm the owner still intends publication and explicitly approve the
  visibility change. Check that local recovery bundles are not included in any
  manually uploaded archive.

## Security validation

- [x] Reproduce and regress account deletion and device revocation racing a
  token refresh. Both SQL fixtures reproduced a surviving successor. The server
  now locks the live account before locking sessions for refresh, account
  deletion and device revocation. Kotlin lint and all nine targeted tests passed
  in an offline container, using a disposable PostgreSQL in the shared loopback
  namespace and an interface-only Mockito proxy in the scratch test copy.
- [x] Reproduce account deletion racing an initial save and a delayed realtime
  projection on isolated PostgreSQL. The pre-fix initial PUT accepted a stale
  principal, and the delayed event restored the deleted version row. Both paths
  now take the same live-account row lock as deletion.
- [x] Reproduce OAuth state retention through anonymous HTTP starts and an
  expired callback in the isolated API. The pre-fix fixture left nine expired
  rows. Added expiry reclamation and a shared 10,000 pending-state capacity.
  The two offline PostgreSQL runs passed 59 targeted integration and
  architecture tests. Kotlin and OpenAPI lint passed.
- [ ] Verify native login-code binding on isolated macOS. The Apple session
  contract binds duplicate custom-scheme callbacks to the initiating session.
  Runtime interception and injection were untested because there was no
  isolated macOS GUI environment.
- [x] Isolate the developer benchmark evaluator. Its Python worker enforces CPU,
  address-space and wall-clock limits. The Linux fixture passed a correct
  answer, a CPU-heavy answer, a large allocation and forbidden syntax checks.

The server candidates concern preserved online functionality. The default
v0.1.0 macOS app is local-only. The developer evaluator is outside the app.

## Before first API deployment

- [ ] Configure a unique random 256-bit BATTLE_SEED_ENCRYPTION_KEY via deployment
  Secrets, with no test vector or production fallback. Verify presence without
  printing its value. Plan key rotation before encrypted data exists.
- [ ] Confirm the test Spring profile is inactive; configure DB credentials,
  GitHub OAuth values and the actual HTTPS callback/API host in the deployment
  environment, not source control.
- [ ] Apply reviewed Flyway migrations, run health/readiness smoke and verify
  persistent module-event failure/retry observability in the target environment.
- [ ] Run existing concurrency/consistency tests before release and record limits:
  scenario tests do not prove arbitrary load, multi-instance failover or saturation.

No API is deployed as of the review; production verification is currently not
applicable, not a completed deployment check.

## Before distributing macOS binaries

- [ ] Add the project license and relevant third-party notices/licenses to the
  app/DMG packaging, then inspect the actual built artifact for inclusion.
- [ ] Decide whether local-only saves need selective migration from the previous
  bundle identity. Back up old preferences privately before first launch. Do not
  overwrite a populated new preference domain or migrate credentials blindly.
  If migration is implemented, test old-only/new-only/both-present/corrupt-data
  cases and make conflict/failure behavior explicit. Until then there is no
  automatic preference or Keychain migration.
- [ ] Configure the real release API host when a backend exists, and validate
  login, save recovery and user-visible error states in an authorized interactive
  session. Previous checks deliberately did not launch the pet application.
- [ ] Verify the final bundle's analytics configuration and include a privacy
  notice consistent with its Mixpanel events and SDK automatic collection.
  The [packaged notice](../operations/macos-privacy.md) reflects pinned SDK
  defaults, and the tracked config leaves tokens empty. A configured token
  enables the SDK.
- [ ] Install the release DMG on a test Mac and verify launch, existing saves,
  architecture, byte size and SHA-256. Capture results for the release notes.
- [x] Attach the existing-artwork DMG and SHA-256 file to the
  [private v0.1.0 draft in Releases](https://github.com/char-labs/PokeAIlday/releases)
  and add the prepared release notes. The attached app uses ad-hoc signing.
- [x] Build the production static site locally with `POKEAILDAY_DMG_URL` set to
  the [v0.1.0 DMG asset URL](https://github.com/char-labs/PokeAIlday/releases/download/v0.1.0/pokeAIlday.dmg).
  `make web-build` passed. The Korean (`/`) and English (`/en/`) download buttons
  point directly to that URL. The anonymous request returned HTTP 404 while
  the repository was private and the release was a draft.
- [x] Download both attachments from the private v0.1.0 draft using the
  authorized `char-yb` account. GitHub's asset digests matched both downloads.
  `shasum -a 256 -c pokeAIlday.dmg.sha256` passed. The downloaded DMG was
  37,109,391 bytes with SHA-256
  `ff97f586f2e9d13678fc02c2f3d1e9f88d32edbedea9e7fb42e3a21be2a793e2`.

## Publication day

Start this sequence after the pre-publication checks above are resolved and the
owner approves publication. Use the approved public source and distribution DMG.

1. Confirm the release target, DMG, SHA-256 attachment and release notes against
   the approved artifacts. If the DMG was replaced, verify the new attachment
   and its checksum.
2. Make the approved public source repository visible and publish the
   `v0.1.0` release on the repository that will host the DMG.
3. While signed out, download the DMG and checksum from the final GitHub asset
   URLs and verify them with `shasum -a 256 -c pokeAIlday.dmg.sha256`.
4. Deploy the static web build with `POKEAILDAY_DMG_URL` set to that verified
   direct DMG URL. If the host rebuilds the site, set the variable in its
   production build environment. The local `.env.production` is Git-ignored.
5. While signed out, open the deployed Korean and English pages, click each
   download button, and confirm both return the DMG verified in step 3.

## Evidence already recorded

- License commit a5fa998 is present locally and remotely.
- Private visibility was confirmed; no visibility change was performed.
- Personal-identifier cleanup and reviewed secret scans completed.
- Post-cleanup API tests: 73 passed. macOS tests: 49 passed. App build passed.
- Rerun affected checks when implementation or distribution inputs change,
  and record the exact source and artifact reviewed for publication.
