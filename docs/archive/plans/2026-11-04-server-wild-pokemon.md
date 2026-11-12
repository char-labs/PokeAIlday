> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/pokemon-catalog.md](../../domain/pokemon-catalog.md), [docs/architecture/server-and-sync.md](../../architecture/server-and-sync.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Server wild Pokémon implementation

Spec: `docs/specs/2026-11-04-server-wild-pokemon-design.md`

- [x] Pin and import 151 species, generation history and 25 natures.
- [x] Store immutable catalog revisions and a switchable active pointer.
- [x] Calculate six stats with independent 0...31 IVs and zero initial EVs.
- [x] Publish V2 party-median level/IV scaling with configurable windows and legacy-IV fallback.
- [x] Route purchases, wild actions and capacity resolution through authenticated server commands.
- [x] Persist command receipts and game documents with JpaRepository; query with jOOQ.
- [x] Preserve authoritative individual data and reject conflicting save overwrites.
- [x] Connect macOS catalog rendering, command execution and individual stat display.
- [x] Document data sources, operating procedure and remaining engine limitations.

Verification uses API unit/PostgreSQL integration/module tests, macOS domain
and tracking tests, app build, OpenAPI lint and repository-layout checks.
No interactive app launch is part of verification.
