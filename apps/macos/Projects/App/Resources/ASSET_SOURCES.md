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
- `BattleSprites/hgss-front-{001...151}.png`: 151 unmodified standard HGSS front images, each 80×80 pixels.
- `BattleSprites/hgss-back-{001...151}.png`: 151 unmodified standard HGSS back images, each 80×80 pixels. Missing backs return nil from the loader so the scene can draw its neutral silhouette; front art is never used to fake a back view.
- `BattleSprites/hgss-front-animated-{001...151}.png`: 151 unmodified animated-front **APNG** files (not GIFs) from the pinned upstream `animated/` directory. Every file has multiple frames (13–58); no animated front is missing in dex 1–151. No back animation or GIF has been imported or invented.
- All 453 files come from PokeAPI/sprites commit `1b3b7c0a538dd2226ae08d0d2f8955125075bbd4`, directory [`sprites/pokemon/versions/generation-iv/heartgold-soulsilver`](https://github.com/PokeAPI/sprites/tree/1b3b7c0a538dd2226ae08d0d2f8955125075bbd4/sprites/pokemon/versions/generation-iv/heartgold-soulsilver). Total original image bytes: 3,074,281.
- The animated canvases are not uniformly 80×80: 106 are 80×80 and the remainder retain their original dimensions up to 134×134. Do not crop or squeeze those animations into an 80×80 box; the scene uses their intrinsic pixel dimensions at integer scale. ImageIO decodes the public APNG frames and the loader samples their recorded durations using a deterministic 60 Hz tick. Motion reduction passes a fixed tick.
- `BattleSprites/hgss-battle-sprites-manifest.json` records each source path, SHA-256, byte count, original canvas size, frame count and durations. `python3 scripts/import-hgss-battle-sprites.py` verifies every hash, PNG chunk CRC, static canvas and animation-frame bounds. Add `--download` only to intentionally re-import the fixed upstream revision.
- `HGSSBattleSpriteStore` caches at most 16 decoded sprite sequences, keys them by resource bundle and unique basename, and performs no runtime network access. Nearest-neighbor rendering is selected in the battle scene.
- This pack contains Pokémon artwork only. No ROM UI atlas, font bitmap, sound/music or proprietary move-animation runtime has been extracted or bundled for this work.

## License scope

The project MIT license does not relicense imported artwork, font files or
third-party metadata. See the repository [third-party notices](../../../../../THIRD_PARTY_NOTICES.md)
for retained upstream terms and the unresolved provenance/permissions of the
numbered Pokémon sprite import.
