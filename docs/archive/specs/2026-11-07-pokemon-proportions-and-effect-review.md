> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Pokémon sprite proportions and move effect review

> Status: Verified
> Last verified against code: 2026-11-07
> Owner: Codex
> Related plan: `../../plans/2026-11-07-pokemon-proportions-and-effect-review.md`

## Intent and approved scope

The user requested review of other move effects and proportional sizing for all Pokémon after Charizard appeared smaller than Charmander. This is a correction to the existing sprite renderer, with no save or combat rule changes.

## Acceptance criteria

- Desktop, summary, evolution and recovery artwork preserve source pixel proportions instead of stretching every species to fill the same box. A 96px reference canvas bounds artwork inside each existing surface.
- Supported level evolution chains do not decrease occupied frame or opaque area; verify all 151 bundled species and Charizard's chain using actual assets.
- Keep original small menu icons and original-canvas battle sprites independent of desktop artwork sizing.
- Carry fractional SPA emission quantities between bursts, including Thunder Shock; verify mapped representative effects produce visible pixels.
- Describe resource mapping separately from full original motion fidelity. No claim of full Nitro VM reproduction.

## Evidence and documentation

Update `../../domain/local-single-player.md` and the original move animation spec. Preserve local state; use the separate QA app for visible checks. Save renders and screenshots under `build/ux-review/`.

## Verification

Presentation92 tests passed (`/tmp/poke-proportion-final-test.log`), including all151 bundled assets and supported level evolution comparisons; Release build passed (`/tmp/poke-proportion-build.log`). Representative6 move overlays rendered visible particles across sampled phases; every mapped texture loads. Source pixel proportions were inspected in a Charmander/Charmeleon/Charizard comparison. The new QA app's desktop Charizard was inspected through computer use. Artifacts: `build/ux-review/proportions-and-moves/`.

The shared sizing correction covers desktop, summary, recovery/evolution artwork and encounter waiting artwork. Small menu icons, battle sprites, and the separate starter confirmation illustration retain their surface-specific original sizing. Body proportions are artwork pixel proportions, not literal Pokédex height scaling. Full original animation movement remains unverified; isolated renders do not establish in-game frame equivalence.
