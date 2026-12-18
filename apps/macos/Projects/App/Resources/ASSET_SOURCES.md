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

- `ItemSprites/item-*.png`: every bag and shop item icon (balls, medicines, PP items, evolution stones, Heart Scale) is decoded unmodified (32×32) by `scripts/export-hgss-revival-items.py` from pret/pokeheartgold commit `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`, using the item_icon NCGR/NCLR ids of `sItemNarcIds` in `src/item.c` (2026-11-29; they replaced 16 PokeAPI images and app-drawn evolution stones). `HGSSRevivalItemSprites.json` records source and image hashes, and `scripts/test-hgss-item-icons.py` checks that every icon the bag names is one of them. Internal artwork only; public snapshots get placeholders from `scripts/public-art.py`.
- Pokémon artwork belongs to its original rights holders; repository availability does not grant an independent artwork license. This app retains its unofficial, non-commercial fan-project scope.
- Images are bundled locally and rendered with nearest-neighbor interpolation; there is no runtime image download.
- `MasterBallArt/` is decoded by `scripts/export-hgss-master-ball.py` from pret/pokeheartgold commit `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`. Item ID 1 uses item_icon_002.NCGR and item_icon_003.NCLR (32×32). Battle graphics use NARC 8 entries 261/83/260/259 (NCGR/NCLR/NCER/NANR). HGSSMasterBall.json records source hashes, cell origins and sequence timings. Internal artwork only.
- `AppIcon.icns` (Release) and `AppIcon-Debug.icns` (Debug, with a "Debug" sash) put `ItemSprites/item-poke-ball.png` on a light rounded plate so every macOS version shows the same shape: `swift apps/macos/scripts/build-app-icon.swift <item-poke-ball.png> <AppIcon.icns> [--debug]`. The bundle icon is also the notification icon.
- `HGSSBagArtwork/*.png`: original HGSS bag pocket icons (open/closed palettes), TM/HM disc item icons, the TM/HM row glyphs ("No.", digits, "HM" label) and the item menu slot, cancel and cursor sprites (`bag-menu-*`, `bag-cancel-*`), the TRASH quantity arrows and A/B buttons (`bag-quantity-*`, `bag-trash-*`), exported unmodified at DS pixel size by `scripts/export-hgss-bag-artwork.py` from pinned pret/pokeheartgold; sources and hashes are in `bag-artwork-manifest.json`. Without them (public snapshots) the bag falls back to the code-drawn pocket glyphs and discs.
- `HGSSMoveRelearnerArtwork/*.png`: the HGSS move relearner (overlay 68, NARC `a/1/1/0`) top and touch screens, the empty move row and TEACH button strip, page arrows and red cursors, exported unmodified at DS pixel size by `scripts/export-hgss-move-relearner-artwork.py` from pinned pret/pokeheartgold; sources, hashes and anchors are in `move-relearner-manifest.json`. Without them (public snapshots) the Heart Scale screen falls back to plain HGSS colours.

## Battle presentation

- `BattleAnimationCatalog.json`: authored, versioned visual frame profiles for Tackle, Wing Attack, named moves sharing flame/water/electric/leaf/ice/psychic effects, and unknown-move fallback. The timings and drawn impact/wing/healing particles are reconstructions, not extracted ROM scripts or original effect atlases.
- `BattleSprites/hgss-front-{001...151}.png`: 151 unmodified standard HGSS front images, each 80×80 pixels.
- `BattleSprites/hgss-back-{001...151}.png`: 151 unmodified standard HGSS back images, each 80×80 pixels. Missing backs return nil from the loader so the scene can draw its neutral silhouette; front art is never used to fake a back view.
- `BattleSprites/hgss-front-animated-{001...151}.png`: 151 unmodified animated-front **APNG** files (not GIFs) from the pinned upstream `animated/` directory. Every file has multiple frames (13–58); no animated front is missing in dex 1–151. No back animation or GIF has been imported or invented.
- All 453 files come from PokeAPI/sprites commit `1b3b7c0a538dd2226ae08d0d2f8955125075bbd4`, directory [`sprites/pokemon/versions/generation-iv/heartgold-soulsilver`](https://github.com/PokeAPI/sprites/tree/1b3b7c0a538dd2226ae08d0d2f8955125075bbd4/sprites/pokemon/versions/generation-iv/heartgold-soulsilver). Total original image bytes: 3,074,281.
- The animated canvases are not uniformly 80×80: 106 are 80×80 and the remainder retain their original dimensions up to 134×134. Do not crop or squeeze those animations into an 80×80 box; the scene uses their intrinsic pixel dimensions at integer scale. ImageIO decodes the public APNG frames and the loader samples their recorded durations using a deterministic 60 Hz tick. Motion reduction passes a fixed tick.
- `BattleSprites/hgss-battle-sprites-manifest.json` records each source path, SHA-256, byte count, original canvas size, frame count and durations. `python3 scripts/import-hgss-battle-sprites.py` verifies every hash, PNG chunk CRC, static canvas and animation-frame bounds. Add `--download` only to intentionally re-import the fixed upstream revision.
- `HGSSBattleSpriteStore` caches at most 16 decoded sprite sequences, keys them by resource bundle and unique basename, and performs no runtime network access. Nearest-neighbor rendering is selected in the battle scene.
- This battle sprite pack contains Pokémon artwork only. The separately imported menu graphics below are not part of the battle sprite pack. No sound/music or proprietary move-animation runtime is bundled.

## HGSS menu UI icons

- `MenuUIIcons/hgss-menu-{pokemon,bag,account}.png`: original 40×32 HGSS menu objects, decoded from
  `files/a/0/1/4`, NCGR members 21/27/33, palette member 15. Two NCER objects (32×32 and 8×32) compose each button.
- `hgss-menu-battle.png` and `hgss-menu-store.png`: original battle-items/items pocket glyphs from
  `files/graphic/bag/bag_graphics/bag_graphics_00016.NCGR`, palette 17, trimmed to visible pixels and enlarged 2×
  with nearest-neighbor sampling, then centered on the original empty menu-button frame.
  They adapt game graphics to this product's extra menu entries; these were not HGSS main-menu entries.
- `hgss-menu-{options,trade,storage}.png`: the original Options, Chat and Log start-menu buttons (NCGR members 39/45/48),
  identified by the action table `ov27_0225CF94` in `asm/overlay_27.s`. Chat and Log are Union Room menu entries; the app uses
  them for Trade and the PC because HGSS has no start-menu button for either.
- `hgss-menu-badge-{boulder,…,earth}.png` and `hgss-menu-badge-crown.png`: the badge entry shows the latest Kanto badge,
  or a crown once Green and Red are beaten ([spec](../../../../../docs/specs/2026-12-01-menu-badge-icon-and-wild-title.md)).
  The badges are the PokeAPI pictures below (`gym-badge-*.png`) reduced to 20 pixels, as the Trainer Card's per-badge
  palette selection is still not decoded; the crown is the app's own pixel art. Both are centred inside the empty
  button's border by `python3 scripts/export-menu-badge-icons.py`, which records hashes in `MenuUIIcons/MenuBadgeIcons.json`.
- `hgss-menu-lounge.png`: HGSS has no start-menu button for a Pokémon Center, so the Lounge uses the Center's floor
  emblem (`pc_room7`, room texture bank `files/a/0/4/4` member 26 with palette `pc_room7_pl`). The 50-pixel emblem is
  reduced to 20 pixels in its own four colours and centred inside the empty button's border. Export:
  `build/lounge-tools/bin/python scripts/export-hgss-lounge-menu-icon.py` (reads the private Lounge artwork);
  `MenuUIIcons/HGSSLoungeMenuIcon.json` records the source and output hashes.
- Source: [pret/pokeheartgold](https://github.com/pret/pokeheartgold/tree/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd),
  pinned revision `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`. `MenuUIIcons/manifest.json` records source and output SHA-256 hashes.
- `python3 scripts/import-hgss-menu-icons.py` verifies local files. `--download` reproduces the import from the pinned public files.
  Nintendo DS LZ10, 4bpp tiles and BGR555 palettes are decoded; palette index zero is transparent.
  Shapes and palettes are preserved, with nearest-neighbor presentation and no runtime download.
- Game artwork remains under its original rights holders; the project license does not relicense these images.

## HGSS shop artwork

- `HGSSShopArtwork/shop-*.png`: the mart touch screen at original DS pixel size, decoded from
  `files/graphic/shop_gra` (sub BG char 16, screens 17..20, palette 15; OBJ char 23, cells 24, palette 22) and the
  YES/NO touch buttons of `files/system/touch_subwindow.narc` with their English lettering cleared.
- Source: pret/pokeheartgold pinned revision `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`; `shop-artwork-manifest.json`
  records sizes, OBJ anchors and SHA-256 hashes. `python3 scripts/export-hgss-shop-artwork.py` reproduces the export.
- Game artwork remains under its original rights holders; the project license does not relicense these images.

## HGSS battle party artwork

- `HGSSBattlePartyArtwork/restore-pp-background.png`: the battle party "Restore which move?" touch screen (screens 8 and 9
  composited) and `move-button-disabled.png` (an empty move slot, from button sheet 21), decoded from
  `files/pbr/b_plist_gra.narc` (char 22, palette 23) at original DS pixel size.
- `HGSSBattlePartyArtwork/command-backdrop.png`: the battle lower-screen backdrop (`BATTLE_MENU_0`), `files/a/0/0/7`
  char 28, palette 246, screen 43, the top 256×192 of the 256×256 map. It uses palette bank 0 only.
- Source: pret/pokeheartgold pinned revision `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`; the layout follows pokeplatinum's
  decompiled `src/battle_sub_menus/battle_party*.c`, which ships a byte-identical NARC. `battle-party-artwork-manifest.json`
  records sizes and SHA-256 hashes. `python3 scripts/export-hgss-battle-party-artwork.py` reproduces the export.
- Game artwork remains under its original rights holders; the project license does not relicense these images.

## License scope

The project MIT license does not relicense imported artwork, font files or
third-party metadata. See the repository [third-party notices](../../../../../THIRD_PARTY_NOTICES.md)
for retained upstream terms and the unresolved provenance/permissions of the
numbered Pokémon sprite import.

## HGSS Pokémon party cards

`PartyUI/`: pinned pret/pokeheartgold revision `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`,
`files/graphic/plist_gra` NCGR/NCLR/NSCR party tiles and palettes. Reproduce with
`scripts/import-hgss-party-ui.py`; manifest records source SHA-256 and palette derivation.
Original Pokémon graphics belong to their respective rights holders.

`PartyUI/party-number-*`: 같은 pinned pret/pokeheartgold의
`files/graphic/font/font_00000005.bin`에서 추출한 원본 숫자·Lv.·슬래시.
`message_printer.c` 및 `party_context_menu.c`의 글리프 오프셋·정렬·팔레트를 따른다.
추출은 `scripts/import-hgss-party-ui.py`, 원본 해시는 `party-ui-manifest.json`에 기록한다.

## HGSS gym-leader sprites

- `TrainerSprites/{boulder,cascade,thunder,rainbow,soul,marsh,volcano,earth}.png`: eight unmodified canonical HGSS trainer PNGs from [smogon/sprites](https://github.com/smogon/sprites/tree/d98f9e5b35e23500bdffdd1237d5482bdee9be49/src/_uncategorized/canonical/trainers/gen4/heartgold-soulsilver), pinned revision `d98f9e5b35e23500bdffdd1237d5482bdee9be49`.
- Mapping: Brock / Misty / Lt. Surge / Erika / Koga / Sabrina / Blaine / Giovanni. The roster follows this project's approved Generation I gym order; Koga uses his HGSS Elite Four sprite and Giovanni uses his HGSS event sprite. Neither is replaced with HGSS Janine or Blue.
- These are **static single-frame PNGs**, not the animated trainer APNGs catalogued by Bulbagarden Archives. The upstream transparent cropped canvases are preserved: 46×52, 52×74, 68×80, 48×78, 76×68, 54×78, 36×80 and 42×80 pixels in the mapping order. Render intrinsic pixels at integer scale with nearest-neighbor sampling; do not stretch every trainer to one size.
- `TrainerSprites/hgss-trainer-sprites-manifest.json` records source paths/URLs, pinned revision, SHA-256, bytes, dimensions and frame count. `python3 scripts/import-hgss-trainer-sprites.py` verifies all eight files offline, including PNG chunk CRCs and exact trainer coverage. `--download` intentionally re-imports the pinned original files; the app performs no runtime download.
- VS composition, character movement, ball trajectory and result transitions are app-authored presentation using these images. No original VS portrait, separate throwing/victory/defeat pose sheet, ROM animation script or sound is imported by this pack. Do not present those authored transitions as frame-exact HGSS animation.
- Original Pokémon artwork retains its rights holders' rights; this import does not establish a redistribution license and is outside the project MIT grant.

## Starter briefcase presentation

`StarterBriefcaseArtwork.swift` draws an authored fixed-view case and balls on a 256×142 logical pixel scene; this is not an imported game model or extracted Nintendo animation. The 12-step ball movement is authored in `StarterBallMotion.swift`. Interaction research used pret/pokeplatinum at revision `80c83a6f1df01bf7404b6d50979bb286ce101433`, [choose_starter_app.c](https://github.com/pret/pokeplatinum/blob/80c83a6f1df01bf7404b6d50979bb286ce101433/src/choose_starter/choose_starter_app.c): cursor stops at the left/right edges, and only the selected ball animates. The archive's model/animation headers were inspected locally but no archive, model, texture, source implementation, or sound was imported. Platinum research does not establish exact Diamond/Pearl frame equivalence. Pokemon previews reuse the existing HGSS battle sprites and their notices above.

## Starter briefcase plates (2026-12-18)

`StarterBriefcaseArtwork/starter-case-*.png` are seven 1024×768 background plates for the two-case starter screen and the Red reward ([spec](../../../../../docs/specs/2026-12-18-starter-briefcase-redesign.md)): `choose` (both closed cases), `opening-kanto`/`-johto` (lid half open), `open-kanto`/`-johto` (inside, three empty loops) and `reward-kanto`/`-johto` (the open case on a summit at dusk). Source: generated for this app from the approved concepts in `docs/design/assets/starter-briefcase/` with Codex `gpt-6.3-astra` on 2026-12-18; not original-game art. They hold no balls, cursor, rings, text or windows: `StarterCaseScene` and `RedRewardView` draw those (the balls are the HGSS capture ball `CaptureBalls/capture-pokeBall-00`, the hand is `HGSSBoxArtwork/pc-hand-open`). The plates live in the private asset repository; without them (public source) the screens draw a flat ground instead (`StarterCasePlates.fallback`).

`StarterBriefcaseArtwork/starter-case-invitation.png` (640×360, transparent) is the desktop invitation with Johto on: the tan and navy cases side by side, light leaking from the lids, sparkles. Same source and wording as the plates (generated for this app with Codex `gpt-6.3-astra`; not original-game art; private asset repository). `StarterInvitationView` draws it at 160×89 points; without it, or with Johto off, it draws the HGSS briefcase (`StarterBriefcaseArtwork`).

## HGSS field exclamation

- `MenuUIIcons/hgss-field-exclamation.png`: original16×16 `sisen_ef` texture, NARC103(`files/a/1/0/3`), member17, pinned pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`.
- Original movement75 (`EmoteExclamationMark`) routes through `MapObjectMovementCmd075_Step0` / `ov01_02200540` to `ov01_02200260`; the loader references model118, animation140 and texture17. The app uses the original raster at2×, including its original border/tail/alpha; it does not bundle the model, animation archive or audio.
- Export: `scripts/export-hgss-field-exclamation.py` with an isolated ndspy4.2.0/Pillow tools environment. `MenuUIIcons/HGSSFieldExclamation.json` records archive/member/output hashes.
- Sources: https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/asm/unk_02062108.s and https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/asm/overlay_01_022001E4.s .

## HGSS encounter field (2026-12-02)

- `HGSSFieldArtwork/`: original textures from pinned pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`, drawn at 2× on the wild-encounter field (docs/specs/2026-12-02-wild-waiting-field-and-party.md). No texture is redrawn.
- Route 29 map textures: `MAP_ROUTE_29` uses `areaDataBank` 2, and `files/a/0/4/2` member 2 names texture set 2 of `files/a/0/4/4`. From it: `hgss-field-ground` (`grass02`), `hgss-field-road` (`road01`), `hgss-field-flower-{0,1}` (`flower01`, `flower02`), `hgss-field-tall-grass-top` (`egrass`), `hgss-field-tall-grass` (`egrass_u`). Palettes are read from their start offset to the end of the palette block, because the textures share palette data.
- Field effects, `files/a/1/0/3`: `hgss-field-grass-cover` (member 22 `ngrass_ani1.1`, the tall grass over a standing object's feet) and `hgss-field-grass-shake-{0,1,2}` (member 16 `e_kusaeff1.1…3`).
- Walking Pokémon: `hgss-field-follower-<dex>.png` for the Kanto 151 from `files/data/mmodel/mmodel` (`MMODEL_FOLLOWER_MON_*` in `include/constants/mmodel.h`). Each sheet holds the two frames facing the camera (third and fourth by texture suffix), in row 0 with palette `tsure_poke0` and in row 1 with the shiny `tsure_poke1`. `-f` sheets are the `_F` female models (Venusaur, Pikachu).
- Export: `scripts/export-hgss-encounter-field.py build/hgss-pret` (a checkout at the pinned commit) with an isolated ndspy 4.2.0/Pillow tools environment. `HGSSFieldArtwork/HGSSFieldArtwork.json` records the source and SHA-256 of every image.

## HeartGold shiny Pokémon (2026-12-03)

- Pictures: `HGSSPokemonEntry/<dex>-<side>-<gender>-shiny.png` are the same characters as the normal sheets with the shiny palette, which `tools/scripts/make_pokegra.py` stores in each species' `back.png` under `files/poketool/pokegra/pokegra/` (pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`). Export: `uv run --with pillow python scripts/export-hgss-pokemon-entry.py`; the normal sheets stay byte-identical.
- Sparkle: `files/a/0/6/1` member 11 (`BATTLE_ANIMATION_SHINY`), which loads particle file 31 (`hgss-spa-031-00.png`) and emitters 0 and 1. Export: `scripts/export-hgss-confusion.py`, then `scripts/export-hgss-move-effects.py` (it now also exports the particle files common animations load). The encounter and send-out tasks (`ov12_0225B494`, `ov12_0225B960`) play it after the cry and entry animation.

## HeartGold confusion common animation (2026-11-09)

- Source: pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`, `files/a/0/6/1`, member6 (`BATTLE_ANIMATION_CONFUSED`).
- Export: `python3 scripts/export-hgss-confusion.py`; output `HGSSMoveEffects/HGSSCommonBattleAnimations.json` records archive/member SHA256 and the exact command words/callbacks. `targetRange:16` is adapter metadata for original controller attacker==defender, not a source word.
- Reuses already imported SPA27 emitter5 textures/parameters; no replacement artwork or new sound recordings. Source sound2001 commands are retained; product audio remains deferred.
- Behavioral sources: `files/battledata/script/subscript/subscript_0037_Confuse.s` through `subscript_0040_SnapOutOfConfusion.s`, `BattleController_EmitPlayStatusEffect` and `include/constants/battle_subscript.h`.

## HeartGold weather common animations (2026-11-11)

- Source: the same archive `files/a/0/6/1`, members19 (rain), 20 (hail), 21 (sandstorm), 22 (sun), selected by `UFC_STATE_*` tempData in `src/battle/battle_controller_player.c`.
- Export: `python3 scripts/export-hgss-confusion.py` writes all common scripts; `memberSHA256s` records each member. `targetRange:16` follows `PlayBattleAnimationFromVar` → `EmitPlayStatusEffect` (attacker==defender, player battler).
- Reuses the already imported SPA258/276/220/259 particles of the matching weather moves; no replacement artwork. The former hand-drawn weather overlay was removed.

## Compact badge case artwork (2026-11-09)

Eight Kanto badge illustrations from [PokeAPI/sprites](https://github.com/PokeAPI/sprites/tree/1b3b7c0a538dd2226ae08d0d2f8955125075bbd4/sprites/badges), pinned commit `1b3b7c0a538dd2226ae08d0d2f8955125075bbd4`, numbered1–8. These are badge illustrations, not claimed HGSS-native sprite exports. Original PNGs are preserved; runtime scales them to32points. `MenuUIIcons/GymBadgeIcons.json` records source IDs, dimensions and SHA256. Reproduce with `python3 scripts/import-gym-badge-icons.py`.

## HGSS naming screen (2026-11-16)

- `HGSSNamingArtwork/`: the HGSS naming screen exported by `scripts/export-hgss-naming-artwork.py` from pret/pokeheartgold at the pinned commit: `files/data/namein` (frame, keyboard boards, OBJ sprites and animation sequences), `files/a/0/3/8` (user window frame 0), `files/graphic/font` (system font glyphs and message palette 8) and `src/naming_screen.c` (layout, colours, cursor rules). `naming-artwork-manifest.json` records every image hash, sequence timing and text colour.
- The Korean release's tab and button labels (가 · ABC · 1/?, DEL · END) are redrawn on the US sprites in their own outline style; the Korean ROM graphics are not public. Hangul glyphs use Galmuri.
- Generated and git-ignored like the other HGSS artwork; distributed through `private-assets`.

## HGSS Trainer Card (2026-11-21)

- `HGSSTrainerCardArtwork/`: exported by `scripts/export-hgss-trainer-card-artwork.py` from pret/pokeheartgold at the pinned commit. `files/a/0/4/9` (NarcId 49, loaded by `asm/overlay_trainer_card_main.s`): card front/back (char 41, screens 47/48) in the six star colours (palettes 0–5), the trainer pictures on the card (char 44, screens 54/55), the lower background and the League Badges case with Gym Leader faces (char 43, screens 50–52, palette 28). `files/demo/intro/intro`: the intro trainer pictures (chars 13/18) and Professor Oak (char 10). Every screen is a full 256×192 layer; `trainer-card-artwork-manifest.json` records SHA-256 hashes.
- Not exported: the badge objects (char 46, cells 58) for the badge case. Their per-badge palette selection (members 30 and 32–39) is not decoded, so the badge case draws the PokeAPI badge illustrations below on the original cells.
- The Kanto row of the original case shows Janine and Blue; this game's fifth and eighth Gym Leaders are Koga and Giovanni, for whom HGSS has no face in this style.
- Generated and git-ignored like the other HGSS artwork; distributed through `private-assets`.

## HGSS player back pictures (2026-11-23)

- `HGSSTrainerBackArtwork/`: exported by `scripts/export-hgss-trainer-back-artwork.py` from pret/pokeheartgold at the pinned commit. `files/a/0/0/6` (NARC_a_0_0_6, chosen by `sub_02070D3C` in `src/pokemon.c`), back pictures 0 (Ethan, files 0–4) and 1 (Lyra, files 5–9): eight 80×80 throw cells each, unmodified. `trainer-back-artwork-manifest.json` records the NARC SHA-256, cell origins, NANR sequences and per-file SHA-256.
- The throw timing and ball arc are reconstructed from the battle display code; see `docs/specs/2026-11-23-hgss-battle-intro-trainer-send-out.md`.
- Generated and git-ignored like the other HGSS artwork; distributed through `private-assets`.

## HGSS Gym Leader battle start (2026-11-23)

- `HGSSGymLeaderArtwork/`: exported by `scripts/export-hgss-gym-leader-artwork.py` from pret/pokeheartgold at the pinned commit. `files/a/0/5/8` leader front pictures (trainer class × 5: NCGR, NCLR, NCER, NANR with per-frame offsets) for Brock, Misty, Lt. Surge, Erika, Koga (class 89), Sabrina, Blaine and Giovanni (class 124); `files/a/1/0/9` gym cut-in (overlay 115) mugshots, colour banners and VS emblem; `files/a/0/0/8` party gauge (palette 110, char 340, cells 341, anim 342). `gym-leader-artwork-manifest.json` records source SHA-256s, cell origins, sequences and per-file SHA-256.
  - Link battle opponents (2026-11-28, spec `2026-11-28-local-network-battle`): `link-trainer-male-0` and `link-trainer-female-0` are the protagonists' front pictures in `files/a/0/5/8` (SHA-256 `f3d726e4c131e2aa3fbd9a8a236755370768db8edf0970aaeaaaff5b5be37e50`) at `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`: trainer class 0 (PKMN TRAINER Ethan) members 0–4 and class 1 (Lyra) members 5–9 (NCGR, NCLR, NCER, NANR, NCBR). One 80×80 cell each, exported at 1× DS pixels (the app draws it at an integer 2× with nearest-neighbour). The manifest lists them under `leaders` as `link-trainer-male` / `link-trainer-female`. `python3 scripts/export-hgss-gym-leader-artwork.py --verify` checks every manifest PNG hash offline.
  - Gauge trainers (2026-12-04, spec `2026-12-04-local-trainer-battles`): `trainer-<id>-0` are the front pictures in `files/a/0/5/8` at `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd` for the fourteen classes (including Ace Trainer M/F, classes 24/25) in `local-trainers-v1.json` (Youngster 2, Lass 3, Camper 4, Picnicker 5, Bug Catcher 6, Hiker 9, Fisherman 11, Black Belt 14, Psychic 49, Firebreather 64, Biker 65, Bird Keeper 69; members class × 5 … class × 5 + 4). No cut-in, as in HGSS for ordinary trainers. The manifest lists them under `leaders` as `trainer-<id>`; `--verify` requires all twelve.
  - Trainer encounter transitions (2026-12-04, same spec): `trainer-transition-day-0` (palette 0, char 4, cells 6, anim 5) and `trainer-transition-night-0…2` (palette 0, char 7, cells 9, anim 8: the ball and its upper and lower halves) from `files/a/1/0/9` (NARC 0x6D, opened by `ov01_021EFB38`) for encounter effects 6 and 7 (`ov119_0225F37C`, `ov119_0225F020`). Stored as `trainerDayTransition` and `trainerNightTransition`. The field camera move of the original is drawn as a 2D zoom.
- HGSS has no cut-in mugshot for Koga or Giovanni. `gym-mugshot-soul-0.png` and `gym-mugshot-earth-0.png` are app-made crops of their unmodified front pictures at 2× (`synthesized: true` in the manifest).
- Generated and git-ignored like the other HGSS artwork; distributed through `private-assets`.

## HGSS trade sequence (2026-11-22)

- `HGSSTradeArtwork/`: exported by `scripts/export-hgss-trade-artwork.py` from pret/pokeheartgold at the pinned commit, NARC `files/a/0/8/9` (NarcId 89, loaded by overlay 71 TradeSequence). The archive is byte-identical to pret/pokeplatinum `res/prebuilt/graphic/demo_trade.narc` (all 28 members), so member use follows pokeplatinum's decompiled `src/cutscenes/trade_sequence/*.c` (commit `485c400f9d7bad10d906d556ba23e5e46d5b3e5e`): affine DS-icon and pillar maps 0/1 (char 2, palette 3 with the time-of-day colours), ring map 4 as one image per ring order, sky 15 (upper and lower screen rows, three times of day), wormhole light pillar 18, cells 7 (light orb, shadow, Poké Ball, sparkle) and streak cells 11. `trade-artwork-manifest.json` records SHA-256 hashes and cell origins.
- The 3D ball model (member 27, NSBMD `trade_psel`) is decoded by the same script: its one shape's display list (24 triangles and 120 quads, position scale 2.0, radius 9.6 units) becomes `trade-ball-model.json` (flat triangles with normals and texture coordinates) and its 64×64 16-colour texture `op_mb` becomes `trade-ball-texture.png`. The app renders it with SceneKit at DS pixel size.
- `trade-tube-send-*.png` and `trade-tube-receive-*.png` are not the original pixels in one place: the script erases the console icon (x 56..199, y 16..175) and draws a MacBook-like laptop there in the backdrop's own two colours (`laptop` in the script, 2026-11-23 user request). The blue pillar and everything else in those images is the original.
- Generated and git-ignored like the other HGSS artwork; distributed through `private-assets`.

## HGSS evolution scene (2026-11-16)

- `HGSSEvolutionArtwork/`: the HGSS evolution scene exported by `scripts/export-hgss-evolution-artwork.py` from pret/pokeheartgold at the pinned commit: `files/a/1/1/9` (evolution SPA: 13 emitters, 5 textures), `files/a/1/1/5` (BG3 character, screen and palette), `files/a/0/3/8` (user window frame 0) and font palette 8. `HGSSEvolutionEffects.json` records the particle program, the message colours and every image hash.
- Generated and git-ignored like the other HGSS artwork; distributed through `private-assets`.
- `HGSSFieldWindowArtwork/`: the HGSS field menu window frame (menus, YES/NO, the money box) exported by `scripts/export-hgss-field-window.py` from pret/pokeheartgold at the pinned commit: `files/a/0/3/8` member 0 (nine 8x8 tiles) with palette member 25, as `LoadUserFrameGfx1(..., frame 0)` loads them. Generated and git-ignored; distributed through `private-assets`.

### Green and Red battle artwork

The special trainer keys are `green` (Viridian first battle) and `red` (Mt. Silver summit). At the pinned HeartGold revision `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`, trainer classes 110/109 use five consecutive members starting at 550/545 in `a/0/5/8`. Green uses mugshot 123–126 and Kanto banner slot 7. Red uses encounter transition 46, with palette 1, character 10, cells 12 and animation 11 in `a/1/0/9`. The eight-by-six randomized window tiles follow overlay 120. The app uses the battle location as the surface behind the transition.

`export-hgss-normal-battlefield.py` uses screen 2 of `a/0/0/7`, character 9 and palette 194 for Viridian Gym, and character 8 and palettes 191–193 for Mt. Silver. It relocates the original platform characters 143/144 (building, OBJ palette 19) or 141/142 (snow, palettes 16–18) from `a/0/0/8` into BG3. The manifests record the input archive digests and filenames.

## Lounge field artwork

Prepared under `private-assets/apps/macos/Projects/App/Resources/HGSSLoungeArtwork/`. The manifest records the map headers, matrix, event, area and land IDs, the source member or byte range of each exported file, and its SHA-256. Source: [pret/pokeheartgold, pinned revision](https://github.com/pret/pokeheartgold/tree/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd).

| Room | Map source | Land member | Event |
| --- | --- | ---: | ---: |
| Frontier interior | Battle Tower reception lobby | 339 | 240 |
| Pokémon Center | Frontier Access 1F | 221 | 480 |
| Poké Mart | Frontier Access Mart | 220 | 482 |
| Communication room | Frontier Access Center B1F | 245 | 481 |
| Pokéathlon Dome 1F (booth source) | `D49R0101`, matrix 154 (2×1; the room model is in the first block, the second has none), area 37 | 282 | 252 |
| Frontier plaza | Battle Frontier outdoors (D32, matrix 230, 3×3 blocks, row-major) | 337, 347, 348, 349, 350, 351, 352, 353, 354 | 243 |

Each room includes the DS model, terrain attributes, prop placements, height data, event layout and texture references. Prop 33 is the usable PC terminal model (`pc01`). The battle tower lobby is a visual base for the Lounge's proposed BP counter. The adjacent openings, walkable Lounge boundary and any upstairs use of the communication room are app-designed. Use source events as references when designing the Lounge; their original exits lead to other game maps.

The plaza (`plaza/`) keeps all nine D32 land blocks the same way, skipping each outdoor block's extra header section (ambient sound tiles). Area 92 supplies the terrain textures (`a/0/4/4` member 92) and outdoor build-model textures (`a/0/7/0` member 90). Nine outdoor build models come from `a/0/4/0`: 34, 262–267, 269 and 270. Camera type 8 comes from the map header. The plaza uses the same lighting template as the rooms. [Map header](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/src/data/map_headers.h)

Twenty-eight transparent actor sheets use 32×32 cells in four columns: the eleven room actors and the seventeen other sprites of the D32 objects. The manifest lists texture names in sheet order (numeric suffix, row-major); this order indexes artwork and does not specify animation timing. The exporter uses the sprite-to-model mapping in the pinned overlay_01_sprite_data.s and constants/mmodel.h.

### Lounge source audit

- **BP exchange.** The two original clerks use BFSW2, model 110, at (45,43) and (52,43) in outdoor map D32. The Tower lobby remains the interior reference. The separate reference/bp-counter directory contains the central source cell (matrix 230, land 350), textures, placements and its three distinct prop models. Its exits and terrain are outside the playable Lounge. The two merchant branches list 26 items and 16 TMs. The manifest preserves price, granted quantity and capacity check separately. Rare Candy checks space for 48 and grants one. This table describes the source game only. [D32 events](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/files/fielddata/eventdata/zone_event/243_D32.json) · [Exchange scripts](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/files/fielddata/script/scr_seq/scr_seq_0076_D32.s)
- **Center recovery.** The nurse counts non-egg party members. The normal player model changes to the healing pose (89/90). Prop 36 anchors six fixed-point positions. The routine spawns ball prop 107 at those offsets, plays its animation 7 with machine prop 37's animation 8, then removes the spawned balls. The manifest records offsets in original 20.12 fixed-point units. The service also has distinct placement and healing sounds. [Nurse script](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/files/fielddata/script/scr_seq/scr_seq_0003.s) · [PokecenterAnimRun](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/asm/overlay_02_02248728.s)
- **PC and communication.** The center 1F terminal has metatile behavior 131 at (11,12). The original player faces north from (11,13). Terminal prop 33 already included both animation slots (102,103). The basement Wi-Fi reception uses WIFISF, model 102. Local Union Room and wireless Colosseum reception use PCWOMAN2 in the original center 1F event data. The Lounge can reuse the app's local communication service there. [Field interaction](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/src/field/field_control.c)
- **Rendering and audio.** Source camera types are 16 for the lobby and 4 for the other three rooms. The original 36-byte camera records, indoor lighting template and room material/shape table are provided. A continuous Lounge camera will need an explicit choice at the seam. Eleven original sound sequences cover room music, healing, PC, selection, stairs and purchase. Sound files are original SDAT FAT members. For playback use the manifest's sequence, bank and ordered wave archive dependencies. [Camera records](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/asm/overlay_01_021EABA8.s)

Rebuild from a clean pinned checkout using Python with ndspy 4.2.0 and Pillow 13.0.0:

```sh
python3 scripts/export-hgss-lounge-artwork.py /path/to/pokeheartgold
```

The app ships only the converted `scenes/` folder (`App/Project.swift` excludes the rest of `HGSSLoungeArtwork/`). `convert-hgss-lounge-scenes.py` builds the Lounge as one room ([spec](../../../../../docs/specs/2026-12-01-lounge-one-room.md)) from the communication room's walls, floor and counters: the two link counters and the back wall's door section slide three tiles east, three plain columns are copied in before the right wall, the room's right counter becomes the heal counter, room row 11 is cut, and the floor emblem (`pc_wifi_mark`) moves to the plaza's centre. The room's PC leaves the heal counter's end; the Tower lobby's floor-standing PC (`pc05`, monitor and body) stands beside the TV on the top-left corner's back wall. Props from the other exported rooms stand along the walls: the TV (`tv01`) and Tower statue (`bf_object01`) with battle-tower textures, the Mart's side counter cut from its room model (mirrored on the right), the doormat (`d_mat01`) with Mart textures, the Pokéathlon Dome's vending machine (`dispenser01`, texture `bender`) with Dome textures at room tile (17, 6), the heal machines (`machine_pc02`, `machine_pc03`) with Center textures (the heal's ball `pc_mb` is written as `lounge-heal-ball.json`, and the `pc_mb`/`pc_moni` pattern frames from `animations/7.bin` and `8.bin` as `lounge-heal-ball-1…4.png`, `lounge-heal-monitor-1…4.png` with `lounge-heal.json`, [spec](../../../../../docs/specs/2026-12-01-lounge-center-heal-animation.md)), and a communication chair (`chair_pc01`) where the old doorway was. The Tower lobby, Center, Mart and Pokéathlon Dome rooms are no longer drawn; the Mart's drink cooler (`shelf_fs04`) is left out, as the room's east edge cut it. The two counter gates (prop 41, `counter_pc04`) and back doors (prop 109, `door_wi01`) are left out of the room and written as their own meshes, `lounge-gate.json` and `lounge-door.json` (model origin at 0); `lounge-layout.json` records where each counter's pair stands (`doors`). The app poses them as the original animations do; the converter reads those BCA0 joint animations (`animations/219.bin` `c_pc04_op`, `220.bin` `c_pc04_cl`, `35.bin` `p_door_op`, `36.bin` `p_door_cl`; `a/1/0/6` members the prop entries in `a/1/0/8` name) and checks the app's numbers against them: the gate turns 10° a frame to 90° about its origin, its far end swinging north; the door moves 1 a frame in x to 9 while its x scale falls from 1 to 0.1. The walkable rows are written by hand in the script (`LAYOUT_ROWS`) and checked against the geometry: an open tile has floor under it and nothing standing on it. The link room's floor is one flat BDHC plate, so every tile stands at height 0. The D32 plaza export is kept as reference only. It ships all of its actor sheets: the bystanders walk the Lounge as guests who give tips ([spec](../../../../../docs/specs/2026-11-30-lounge-guide-npcs.md)), the boy (`gsbabyboy1`) and gentleman (`gsgentleman`) stand in the TV and PC corner, and BFSW2's clerks stand at the Frontier counter. The doormat is an `M` cell; it leaves the Lounge. The doormat arrow texture is taken from `effects/85-h_exit.nsbmd` (`a/1/0/3` member 85, field effect 0x55), whose model carries it inside. The field-object shadow `lounge-field-shadow.png` is the `kage` texture from `effects/31-kage.nsbmd` (`a/1/0/3` member 31, loaded by field effect renderer 0), cut to the 16×16 window its quad shows. It reads only the exported artwork above:

```sh
python3 scripts/convert-hgss-lounge-scenes.py   # --art DIR to read another export
```

## Shiny desktop pets (2026-12-03)

- `PokemonSprites/<dex>-shiny.png` (151) are the desktop pet's first frame in shiny colours, made by `scripts/export-shiny-pet-colors.py` from PokeAPI/sprites commit `1b3b7c0a538dd2226ae08d0d2f8955125075bbd4`, `sprites/pokemon/versions/generation-v/black-white/animated/{dex}.gif` and `shiny/{dex}.gif`.
- 101 species are the pet frame recoloured: each pet colour is one normal Black/White colour (within 3 per channel) with exactly one shiny colour, paired from normal/shiny frames of the same shape. The other 50 pet frames carry retouched colours the original lacks, so they use the original shiny frame closest in shape (user decision 2026-12-03). `PokemonShinySprites.json` records the method, frame, shift and SHA-256 of each source and output.

## Shiny mini pet icons (2026-12-03)

- `PokemonMenuIcons/menu-<dex>-shiny.png` (151) are the HGSS menu icons `menu-<dex>.png` with colours changed by hand; pixels and shape are unchanged. HGSS has no shiny icons (`Boxmon_GetIconNaix`, `GetMonIconPaletteEx`) and the icons share three palettes, so `scripts/shiny-mini-pet-icon-colours.json` maps each species' icon colours to the colour of the same part in the HGSS shiny battle picture (`HGSSPokemonEntry/<dex>-front-*-shiny.png`). User decision 2026-12-03: colour the HGSS icon, not another picture.
- `PokemonShinyMenuIcons.json` records the SHA-256 of each input and output. Export: `uv run --with pillow python scripts/export-shiny-mini-pet-icons.py`.

## Johto species #152–251 (2026-12-17)

- The scopes above now run to dex 251. `scripts/install-johto-assets.py` copied the new files from a staging export made by the same scripts and pinned sources as dex 1–151, with only the species range widened; files for 1–151 were kept. Details and checks: [Johto asset check](../../../../../docs/qa/2026-12-17-johto-assets.md).
- Same sources and revisions as the Kanto sections above, recorded the same way: `BattleSprites/` in `hgss-battle-sprites-manifest.json` (every file with SHA-256), shiny pets in `PokemonShinySprites.json` and shiny mini icons in `PokemonShinyMenuIcons.json` (species 1–251), `HGSSFieldArtwork/` followers 152–251 in `HGSSFieldArtwork.json`, and `HGSSPokemonEntry/` through the source archive hashes in `HGSSPokemonEntry.json`. The two shiny manifests also hold the SHA-256 of the plain pet picture and plain mini icon each shiny one was made from.
- `BattleSprites/hgss-{front,back}-172.png` (Pichu) are not the PokeAPI pictures, which show another pose. They are the frames of the ROM entry sheets `HGSSPokemonEntry/172-{front,back}-male.png`, and the manifest records that `sourcePath`.
- Unown: 81 letter pictures `BattleSprites/hgss-{front,back,front-animated}-201-<form>.png` for the 27 forms other than A. The manifest records each one; the static letters equal the ROM entry sheets. Per-form battle offsets are in `HGSSPokemonPictureMetadata/unown-forms.json` (`height_o.narc`). The other letter pictures (`PokemonSprites/201-<form>*`, `PokemonMenuIcons/menu-201-<form>*`, `HGSSFieldArtwork/hgss-field-follower-201-<form>.png`) are not in any manifest.
- `ItemSprites/item-{metal-coat,dragon-scale,up-grade,dragon-fang}.png`: same export and revision as the other item icons, recorded in `HGSSRevivalItemSprites.json`.
- Johto badges `MenuUIIcons/gym-badge-{zephyr,…,rising}.png` are PokeAPI badges 9–16 at the pinned commit, recorded in `GymBadgeIcons.json`; their menu buttons `hgss-menu-badge-*.png` are recorded in `MenuBadgeIcons.json`. Both scripts reproduce them byte for byte. The app does not show them yet.
- Not read by the app yet and not in any manifest: 14 `TrainerSprites/` card pictures of Johto opponents (smogon/sprites `d98f9e5b35e23500bdffdd1237d5482bdee9be49`), Johto opponents in `HGSSGymLeaderArtwork/` (`a/0/5/8`, `a/1/0/9`; `johto-opponents.json` holds their cells and timing, not hashes) and `HGSSEggArtwork/` (`a/1/1/5`, `a/1/1/6`; egg front and icon from `otherpoke/egg`). The QA note lists their source members.
- `HGSSMoveTiming.json` cry lengths for 152–251 were measured in a rebuilt ROM (SHA-1 `135d30f6dc24dbe1736c6c577f5b3543ea8d4d32`) and may differ by one tick from the Kanto run; `scripts/hgss-measured-move-timing.json` records the method under `cryCapture.species152To251`.
- Public snapshots get placeholders for 1–251 and five Johto evolution items (metal-coat, kings-rock, dragon-scale, up-grade, sun-stone) from `scripts/public-art.py`.
