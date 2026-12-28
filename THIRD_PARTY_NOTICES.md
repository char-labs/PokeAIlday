# Third-party notices

## Scope of the project license

The root [MIT license](LICENSE) applies to original PokeAIlday code and documentation to the extent its contributors hold the necessary rights. Third-party code, data, artwork, fonts, names and trademarks retain their respective terms and are not relicensed by this project.

PokeAIlday is operated as an unofficial, non-commercial fan project. This describes the project's operation; it does not add a non-commercial restriction to MIT-licensed code. No affiliation, sponsorship or endorsement by Pokémon rights holders is claimed. Neither MIT nor this notice grants permission to use or redistribute third-party Pokémon assets or trademarks.

## Asset licensing status

This policy covers artwork, animation, audio, fonts and associated asset metadata
under `apps/macos/Projects/App/Resources/`, `apps/web/public/` and `private-assets/`,
including copies packaged in the website, app or DMG. These directories contain
mixed content; a license for one identified file or group does not license its
siblings.

- An asset without an explicit file- or directory-specific license notice has no
  documented reuse license in this repository. Applicable notices may be recorded
  below, in an accompanying license file or sidecar, or in an explicitly scoped
  asset notice. Existing third-party terms remain authoritative within their scope.
- Where copyright or licensing information is missing, treat that information as
  unknown. This does not mean the asset has no copyright holder, is public domain,
  or may be copied, modified or redistributed without permission. A known copyright
  holder does not by itself establish a reuse license.
- Source URLs, upstream repository licenses, import scripts, checksums and manifests
  record provenance; they do not establish that an upstream distributor can grant
  rights to third-party artwork. Likewise, inclusion in a public repository or
  downloadable DMG does not itself grant those rights.
- The root MIT license does not fill gaps in third-party asset permissions. Before
  redistributing an asset, establish the applicable rights and terms and retain the
  required notices. Unresolved permissions remain unresolved after adding this
  notice; this is not a clearance for public distribution.

The repository currently has no `REUSE.toml` files and does not claim REUSE
compliance. [REUSE](https://reuse.software/spec/) supports explicit per-file and
directory annotations, including `REUSE.toml` and `.license` sidecars. This policy
also recognizes the scoped notices and bundled licenses described in this document;
the absence of `REUSE.toml` alone does not invalidate an otherwise documented license.

## Pokémon sprites and associated frame metadata

- Files: `apps/macos/Projects/App/Resources/PokemonSprites/{1...151}.png` and matching `.json` frame metadata.
- The recorded import source is the local `pokerogue-assets-beta/images/pokemon` asset directory; see the [original import plan](docs/plans/2026-11-01-pokeailday-migration-and-kanto-data.md) and [asset inventory](apps/macos/Projects/App/Resources/ASSET_SOURCES.md).
- The recorded import does not identify an upstream revision or establish a redistribution license for these files. They are excluded from the project's MIT grant. Their original provenance and applicable permissions must be resolved before public asset distribution. Do not infer licensing from the source directory name or from a related game's source-code license.
- The GitHub profile pet feature draws the first frame of one of these sprites into a GIF that the app writes to the user's own GitHub profile repository (`pokeailday-pet.gif`) when the user connects it. The same limitations apply to that copy.

## Item images from PokeAPI/sprites

- Files: `apps/macos/Projects/App/Resources/ItemSprites/item-*.png`.
- [Pinned source](https://github.com/PokeAPI/sprites/tree/1b3b7c0a538dd2226ae08d0d2f8955125075bbd4/sprites/items), revision `1b3b7c0a538dd2226ae08d0d2f8955125075bbd4`.
- The upstream notice identifies image contents as copyright The Pokémon Company and describes the repository as CC0 1.0 Universal. The [complete upstream notice](licenses/PokeAPI-sprites-LICENCE.txt) is retained verbatim, including its limitations concerning third-party rights. This project does not represent CC0 as clearing Pokémon artwork or trademark rights.

## HGSS battle images from PokeAPI/sprites

- Files: `apps/macos/Projects/App/Resources/BattleSprites/hgss-front-*.png`, `hgss-back-*.png` and `hgss-front-animated-*.png`.
- [Pinned source](https://github.com/PokeAPI/sprites/tree/1b3b7c0a538dd2226ae08d0d2f8955125075bbd4/sprites/pokemon/versions/generation-iv/heartgold-soulsilver), revision `1b3b7c0a538dd2226ae08d0d2f8955125075bbd4`.
- Scope: standard dex 1–151, 151 front PNGs, 151 back PNGs and 151 multi-frame front APNGs (453 original images, unmodified). No back animation, original UI atlas, ROM font bitmap or sound is part of this import.
- Per-file source paths, SHA-256 checksums and frame metadata are retained in the [battle manifest](apps/macos/Projects/App/Resources/BattleSprites/hgss-battle-sprites-manifest.json). The [import/verification script](scripts/import-hgss-battle-sprites.py) checks the pinned import without runtime downloads.
- The upstream notice identifies image contents as copyright The Pokémon Company and describes the repository as CC0 1.0 Universal. The [complete retained upstream notice](licenses/PokeAPI-sprites-LICENCE.txt) applies with its third-party-rights limitations. This project does not treat CC0 or the project's MIT license as clearing Pokémon artwork or trademark rights.

## Pokémon catalog data from PokeAPI

- Korean move display names in `apps/macos/Projects/Domains/Pet/Domain/Sources/MoveDisplayName.swift` use IDs 1–467 and Korean/English rows from `move_names.csv` at the same pinned PokeAPI revision below. These display names remain subject to the upstream data license and are not newly authored Pokémon terminology.

- Imported species/stat/nature data and HGSS moves, learnsets and type-matchup data are generated by `scripts/import-hgss-catalog.py` and `scripts/import-hgss-battle-catalog.py` into catalog migrations.
- `local-hgss-machine-compatibility.json` filters `machines.csv` and `pokemon_moves.csv` to HeartGold/SoulSilver (version group 10), machine learning (method 4), and the first 151 species.
- The six starters' categories, heights, weights and Pokédex entries in `apps/macos/Projects/Domains/Pet/Presentation/Sources/StarterDexCard.swift` and `StarterSelectionState.swift` use Korean/English rows of `pokemon_species_names.csv`, `pokemon.csv` and `pokemon_species_flavor_text.csv` (Pokémon X, version 23) at the same pinned revision. The Pokédex entries are verbatim original game text whose rights remain with the Pokémon rights holders; they are excluded from the project MIT grant.
- [Pinned CSV source](https://github.com/PokeAPI/pokeapi/tree/e5b79b2e15d7c50735a945936afd4cd1cfd94eae/data/v2/csv), revision `e5b79b2e15d7c50735a945936afd4cd1cfd94eae`.
- The [upstream copyright, redistribution conditions and disclaimer](licenses/PokeAPI-LICENSE.md) are retained verbatim. Generated catalog data is not represented as newly MIT-licensed Pokémon content.

## HGSS English game text from pret/pokeheartgold

- Files: `apps/macos/Projects/Domains/Pet/Domain/Resources/game-text-en.json` (English Pokémon, move, ability, nature, type and item names/descriptions) and the HGSS-derived English battle sentences in `localization-en.json` in the same directory.
- [Pinned source](https://github.com/pret/pokeheartgold/tree/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/files/msgdata/msg), revision `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`, generated by [`scripts/import-hgss-english-text.py`](scripts/import-hgss-english-text.py).
- The text is original game text whose rights remain with the Pokémon rights holders. The decompilation project's repository location does not establish permission to redistribute it, and it is excluded from the project MIT grant.

## Galmuri fonts

- Files: `apps/macos/Projects/App/Resources/Fonts/Galmuri11.ttf`, `Galmuri11-Bold.ttf` and `Galmuri9.ttf`.
- Version 2.39.2, distributed unmodified from [Galmuri](https://github.com/quiple/galmuri).
- Copyright (c) 2019-2023 Minseo Lee. Licensed under SIL Open Font License 1.1; the [complete bundled font license](apps/macos/Projects/App/Resources/Fonts/Galmuri-LICENSE.txt) remains authoritative.

- The letters in `apps/web/public/brand/logo.svg` and `logo-dark.svg` are vector paths shaped after Galmuri11 Bold.

## PokeAIlday logo and icon

- Files: `apps/web/public/brand/*.svg`.
- Drawn for this project with OpenAI's GPT through Codex on 2026-12-28. They contain no copied game artwork. The symbol refers to the Poké Ball, whose design and trademark rights remain with the Pokémon rights holders, so the logo and icon are excluded from the project's MIT grant.

## Dependencies and distribution

Third-party dependencies retain their own licenses. Package manifests and lockfiles identify dependency versions; this document is not a complete transitive dependency license inventory. Distributors must retain applicable dependency notices and include relevant asset/data/font notices with binaries containing those materials. Adding these notices does not establish that every bundled asset has distribution permission.

## Sparkle 2.10.1

macOS app update framework: https://github.com/sparkle-project/Sparkle (pinned exact version).
Copyright Sparkle contributors. License and bundled dependency notices: [Sparkle license](licenses/Sparkle-LICENSE.txt).

## Mixpanel Swift 7.1.0

Copyright 2022 Mixpanel, Inc. Licensed under Apache License 2.0. See the
[license from the pinned SDK revision](licenses/Mixpanel-Swift-LICENSE.txt).

## HGSS gym-leader images from Smogon sprites

- Files: `apps/macos/Projects/App/Resources/TrainerSprites/{boulder,cascade,thunder,rainbow,soul,marsh,volcano,earth}.png`.
- [Pinned canonical HGSS source](https://github.com/smogon/sprites/tree/d98f9e5b35e23500bdffdd1237d5482bdee9be49/src/_uncategorized/canonical/trainers/gen4/heartgold-soulsilver), revision `d98f9e5b35e23500bdffdd1237d5482bdee9be49`.
- Eight original game trainer sprites are imported unmodified from the upstream canonical directory, with upstream transparent cropped canvases retained. The [trainer manifest](apps/macos/Projects/App/Resources/TrainerSprites/hgss-trainer-sprites-manifest.json) records exact source paths, hashes, dimensions and single-frame PNG metadata. The [verification/import script](scripts/import-hgss-trainer-sprites.py) defaults to offline validation.
- The original Pokémon artwork remains the property of its respective rights holders. Neither the upstream repository location nor this project's MIT license establishes permission to redistribute that artwork. These files are excluded from the project MIT grant.
- The imported files contain no separate VS portrait or original throw/victory/defeat animation frames. The application's VS composition and movement/result transitions are original presentation code using these static images.
