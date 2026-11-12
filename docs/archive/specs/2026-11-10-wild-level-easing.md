> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Wild encounter level easing

> Status: Verified
> Last verified against code: 2026-11-10
> Owner: Product owner

## Intent and decision

The user requested a small reduction in newly encountered wild Pokémon levels. Shift the existing local party-median window down two levels, from median −2...+2 to median −4...0. This is a contained tuning choice under that request.

## Acceptance criteria

- New local encounters draw uniformly from median −4...median, clamped to levels 2...100, then respect the species minimum level.
- Use the whole owned roster median, including the existing integer average for an even roster.
- Existing pending encounters and battles retain their Pokémon. Do not migrate saved instances.
- Species selection, IVs, encounter frequency, badge requirements, gym opponents and server rules remain unchanged.

## Documentation and verification

Update [local single player](../../domain/local-single-player.md). Validate low/high levels, odd/even party medians, species floors and pending encounter preservation with `LocalWildLevelTests`, then run the PetDomain suite.

## Verification evidence

- Before implementation, the two focused tests ran and the new range assertions failed against the old policy.
- After implementation, the full PetDomain suite passed: 308 tests in 60 suites. Coverage includes 600 seeded encounters and pending encounter preservation.
- PokeAIlday app build succeeded; the installed local test app was updated and relaunched. Executable hash matches the build. No save migration or encounter reset was performed.
