# Sprite resource scope

The Pokémon sprite import contains numbered Gen 1 sprite image files and matching frame metadata for dex numbers 1 through 151. Fonts are a separate dependency listed below.

- Allowed file pattern: `PokemonSprites/{1...151}.png` and `PokemonSprites/{1...151}.json`
- Import date: 2026-11-01
- Excluded from this app: source code, gameplay data, UI assets, documentation, manifests, and branding from the local asset source.

## Fonts

- `Fonts/Galmuri11.ttf`, `Fonts/Galmuri11-Bold.ttf` and `Fonts/Galmuri9.ttf`: Galmuri 2.39.2, https://github.com/quiple/galmuri
- Distribution: https://unpkg.com/galmuri@2.39.2/dist/ (unmodified font files).
- License: SIL Open Font License 1.1; bundled as `Fonts/Galmuri-LICENSE.txt`.
- Registered at process startup through Core Text; the pixel interface uses the regular and bold PostScript names.
- Reference-screen body text uses Galmuri11 at 22pt and secondary text uses Galmuri9 at 18pt, both at twice the native pixel height. These are Korean pixel-font substitutions, not the HGSS ROM's font bitmaps.

## Item sprites

- `ItemSprites/item-*.png`: 16 unmodified item images from PokeAPI/sprites, pinned commit `1b3b7c0a538dd2226ae08d0d2f8955125075bbd4`.
- Source directory: https://github.com/PokeAPI/sprites/tree/1b3b7c0a538dd2226ae08d0d2f8955125075bbd4/sprites/items
- Pokémon artwork belongs to its original rights holders; repository availability does not grant an independent artwork license. This app retains its unofficial, non-commercial fan-project scope.
- Images are bundled locally and rendered with nearest-neighbor interpolation; there is no runtime image download.
- Pocket glyphs are drawn in code from the HGSS blue/white icon reference, not imported binaries.

## Battle presentation

- `BattleAnimationCatalog.json`: authored, versioned visual frame profiles for Tackle, Wing Attack, named moves sharing flame/water/electric/leaf/ice/psychic effects, and unknown-move fallback. The timings and drawn impact/wing/healing particles are reconstructions, not extracted ROM scripts or original effect atlases.
- The renderer reuses the existing loaded Pokémon sprites for both sides. No original back-facing sprite pack, battle sound/music or proprietary move-animation runtime has been bundled.

## License scope

The project MIT license does not relicense imported artwork, font files or
third-party metadata. See the repository [third-party notices](../../../../../THIRD_PARTY_NOTICES.md)
for retained upstream terms and the unresolved provenance/permissions of the
numbered Pokémon sprite import.
