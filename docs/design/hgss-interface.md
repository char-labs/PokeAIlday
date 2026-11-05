# HGSS interface reference system

The visual authority is the referenced HeartGold/SoulSilver GUI. This document records the reusable implementation baseline and Korean-language adaptations. Menus remain single-screen; battle now uses the original upper/lower display roles. It does not certify pixel equality with a ROM capture. See the [battle reference research](hgss-battle-reference.md).

## Coordinates and spacing

Production tokens live in `HGSSInterface.swift`. `HGSS.ds(n)` maps a DS logical coordinate to two internal points. Each display is 256×192 logical pixels / 512×384 internal pt. Battles stack two displays and use only integer DS display scales (1×/2×); other menu presentation remains unchanged. Retina backing scale does not change logical coordinates. Dimensions below are reference-guided reconstruction coordinates, not a claim that they were extracted from ROM tile maps.

| Component                 | DS units | macOS points |
| ------------------------- | -------: | -----------: |
| Canvas                    |  256×192 |      512×384 |
| Item-screen inset         |        2 |            4 |
| Pocket/currency header    |       32 |           64 |
| Item slot height          |       36 |           72 |
| Slot column/row gap       |        4 |            8 |
| Three-row grid height     |      116 |          232 |
| Header-to-grid gap        |        4 |            8 |
| Grid-to-footer gap        |        8 |           16 |
| Item footer height        |       28 |           56 |
| Party card minimum height |       42 |           84 |
| Party row gap             |        6 |           12 |
| Party right-column offset |        9 |           18 |
| Summary label width       |       58 |          116 |
| Summary row height        |       14 |           28 |

The item-screen vertical budget is exactly `2 + 32 + 4 + 116 + 8 + 28 + 2 = 192`. These screens own their full canvas. Do not place another common header, scroll container or footer around them. The summary also owns its full canvas and its return action. The party screen omits the common header so six cards fit above its prompt.

## Typography and pixels

- Body/item names: Galmuri11-Regular 22pt (11×2).
- Secondary quantities/prices: Galmuri9-Regular 18pt (9×2).
- Blue game buttons: 22pt lettering, minimum 44pt height, stepped border and two flat blue highlight bands.
- Item assets: source 30×30 pixels displayed in a 60×60pt box with nearest-neighbor interpolation. Do not reintroduce the former 40pt scaling (4/3), which gave pixels unequal widths.
- Separate primary item name and secondary quantity/price; center the second line within the text pane, matching the reference's hierarchy.
- The original font and party miniature sprites have not been imported. Existing Pokémon battle sprites and Korean font substitutions remain explicit differences.

## Component/state rules

`HGSSItemBrowser` owns six slots, paging, pocket selection, an explicit return action and item selection. `HGSSPartyGrid` / `HGSSPartyCard` own stagger and party metrics. `HGSSFrame`, `HGSSHPBar`, `HGSSButtonStyle` and `HGSSResourceSprite` share rendering primitives.

Party sprites occupy an 80pt left pane, preserving the reference's name/HP-bar indentation rather than starting text immediately beside a 50pt icon pane. The small Poké Ball mark uses whole 4× pixel cells on the party screen and 2× cells in the summary header. `HGSSPromptBar` is shared by the production party/footer and its offscreen fixture. Escape still dismisses the popover when its common header is hidden.

Party cards use a 64×64pt Pokémon image in production and offscreen fixtures. Keep the Poké Ball mark inside the card's vertical content padding; a negative vertical offset makes it overlap the top frame at that image size.

The normal shop uses the original all-offer paged grid and currency header, without the previous invented category toolbar. The bag shows only the app's supported pockets; it does not advertise nonexistent mechanics. Selected slots use a red outer edge with a white inset; absent entries use dotted outlines. There is one selected slot at a time. Page/pocket changes reset selection. Removed inventory entries close their action panel.

The original DS could show descriptions on its other screen. This single-screen app uses a compact selection/action overlay, preserving the full grid's reference proportions. Purchase and recovery continue through existing server commands. The app menu/close controls in the header, representative-pet actions, PP pocket split and stat IV annotations are product extensions, not original HGSS widgets.

## Reference comparison and verification

| Surface | Evidence                                                                                                                                                                           | Correction in this audit                                                                                                               |
| ------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- |
| Bag     | [HGSS Key Items pocket](https://guidestrats.com/pokemon-hgss-apricorn-box/)                                                                                                        | Restore slot height, pocket strip, page footer and full canvas; remove always-visible extra description row.                           |
| Shop    | [HGSS Athlete Shop](https://guidestrats.com/pokemon-hgss-pokeathlon/), [shared normal-mart renderer](https://github.com/pret/pokeheartgold/blob/master/src/overlay_03/shop_menu.c) | Full currency header, six-slot proportions, centered prices, larger return control; remove category toolbar.                           |
| Party   | [HGSS party capture](https://x.com/no_dupes/status/1811481107184967771)                                                                                                            | Larger cards, shared row gap/right offset, remove duplicate header.                                                                    |
| Summary | [HGSS skills capture](https://guidestrats.com/pokemon-hgss-kings-rock/)                                                                                                            | Inset the table inside its coral frame, center slate labels, restore HP bar on skills page, separate IV notes from actual stat values. |

`HGSSVisualAuditTests` renders the production components with `ImageRenderer` at 512×384. Test resources use the same bundled fonts and images; tests assert resource availability, actual PostScript names, image dimensions and visibility of all three item rows. Local artifacts are generated in `docs/generated/hgss-audit/` (ignored by Git). No window or production application is launched.

This verifies offscreen components, not interactive popover anchoring, native focus, clicks, live server states or exact pixel equivalence. Battle presentation has a separate [animation spec](../specs/2026-11-04-hgss-battle-animation.md) and offscreen frame/GIF checks. Account and badge pages remain outside the reference-screen comparison; they must not inherit a blanket claim of HGSS reproduction.

Observed validation for this audit: `make macos-test` passed 37 tests (24 domain, 5 token tracking, 8 presentation including 3 offscreen tests); app `xcodebuild ... build`, `make layout-check` and `git diff --check` passed. Four component images (party, bag, shop, skills summary) were produced; the bag/shop/summary and party composition were inspected against the linked references. The artifact fixtures use illustrative local data, not a live account or server response.

## Desktop game-panel exterior

The pet now presents a custom borderless, nonactivating panel instead of native popover chrome; see [panel spec](../specs/2026-11-04-pixel-game-panel.md). The original 512×384 canvas is framed by an 8pt stepped dark-teal bezel, a 28pt title strip and a 4pt authored pixel shadow. Total footprint is 532×432pt. There is no native arrow, rounded backdrop or system window shadow. The shell close button stays available while in-canvas server commands are disabled. Existing menu/return controls remain in their screens; duplicate in-canvas close buttons were removed.

The presenter tracks the pet window, flips left near a right edge and constrains its frame to the visible display area. Outside clicks, Escape, hiding, sleep and the close control update the same presentation binding used by battle cancellation. The invisible anchor does not intercept pet clicks or drags. Native confirmation dialogs and the pet's right-click menu remain outside this exterior refinement.

Offscreen shell fixtures use production components and illustrative party/shop state. They preserve the existing font and assets. Placement tests cover flips, visible-frame clamping, displays with negative coordinates and fixed-size fallback on tiny visible areas. Live focus, outside clicks, Spaces and display changes still require interactive verification; the production application was not launched.

## Keyboard interaction

[Keyboard spec](../specs/2026-11-04-game-keyboard.md) defines window-local routing. Arrows and 1–6 move the same visible selection used by mouse controls; Enter/Space confirm. Items require opening their action panel before execution. Disabled battle commands are skipped during directional navigation. Summary left/right changes tabs, A chooses the representative pet when permitted and H opens recovery tools. Learning overlays own input before their underlying screen; Escape postpones learning and never silently declines a move.

The shell includes a compact hint and an accessible `?` button. `?`/F1 opens a pixel-styled help overlay without altering the 512×384 canvas. Command+1…6 opens party, battle, bag, shop, badges and account respectively; M opens the menu. Brackets or Page Up/Down change item pages; Tab/Shift+Tab change bag pockets. Auxiliary account, badge and recovery buttons retain native Tab/Space navigation. Escape/B returns from nested screens before dismissing the top-level menu. Purchase, move replacement, release and account conflict policies remain unchanged.

Keyboard handlers run only for the key game panel and pass through text editing and unrelated modifier combinations. Held activation keys are consumed without repeating actions. Hidden/disabled screens cannot route gameplay actions; help and close remain available during network work. Live keyboard focus and VoiceOver still require interactive testing once application launch is authorized.
