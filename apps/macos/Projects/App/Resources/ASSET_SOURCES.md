# Sprite resource scope

The Pokémon sprite import contains numbered Gen 1 sprite image files and matching frame metadata for dex numbers 1 through 151. Fonts are a separate dependency listed below.

- Allowed file pattern: `PokemonSprites/{1...151}.png` and `PokemonSprites/{1...151}.json`
- Import date: 2026-11-01
- Excluded from this app: source code, gameplay data, UI assets, documentation, manifests, and branding from the local asset source.

## Fonts

- `Fonts/Galmuri11.ttf` and `Fonts/Galmuri11-Bold.ttf`: Galmuri 2.39.2, https://github.com/quiple/galmuri
- Distribution: https://unpkg.com/galmuri@2.39.2/dist/ (unmodified font files).
- License: SIL Open Font License 1.1; bundled as `Fonts/Galmuri-LICENSE.txt`.
- Registered at process startup through Core Text; the pixel interface uses the regular and bold PostScript names.
