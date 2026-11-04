# Private repository publication preparation

This is preparation only. Repository visibility remains private; none of these
steps authorize a visibility change or public release.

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
