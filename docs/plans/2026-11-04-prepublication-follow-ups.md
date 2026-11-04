# Public repository and distribution follow-ups

Status: Pending future publication/deployment decisions
Owner: PokeAIlday maintainer
Related review: [Private repository preflight](../operations/private-repository-preflight.md)

The repository remains private. This checklist does not authorize a visibility
change, deployment, credential rotation, deletion of remote artifacts or release.

## Before changing repository visibility

- [ ] Resume the owner-deferred GitHub remote review with an authorized account.
  Inspect all Actions logs/artifacts, releases/assets and retained historical
  links. Record what was inspected and any inaccessible/expired items. Never
  paste credentials or private log contents into public issues.
- [ ] Resolve provenance and redistribution permission for the original numbered
  Pokémon sprites and frame metadata identified in THIRD_PARTY_NOTICES.md. Record
  upstream revision and applicable permissions, or choose an approved replacement
  or asset-free distribution. Preserve attribution; notices alone do not establish
  permission. Removing current files alone does not remove them from Git history.
- [ ] Re-run Gitleaks over all reachable history and current publishable source.
  Review any new findings individually; keep the deterministic test-vector
  exception narrowly scoped. Rotate any real exposed credentials before cleanup.
- [ ] Confirm the owner still intends publication and explicitly approve the
  visibility change. Check that local recovery bundles are not included in any
  manually uploaded archive.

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
- [ ] Preserve the unsigned/unnotarized development-DMG boundary until signing
  and notarization are actually completed and verified.

## Evidence already recorded

- License commit a5fa998 is present locally and remotely.
- Private visibility was confirmed; no visibility change was performed.
- Personal-identifier cleanup and reviewed secret scans completed.
- Post-cleanup API tests: 73 passed. macOS tests: 49 passed. App build passed.
- Latest changes are documentation only; rerun affected checks when implementation
  or distribution inputs change, and update this checklist with dated evidence.
