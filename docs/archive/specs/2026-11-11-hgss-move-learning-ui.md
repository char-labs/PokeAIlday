> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# HGSS move replacement screen

> Status: Verified
> Last verified against code: 2026-11-11
> Owner: product owner
> Related plan: ../plans/2026-11-11-hgss-move-learning-ui.md

The user requests the original HeartGold move replacement UI shown when learning a fifth move. Replace the incorrect yellow ribbon-page background with the actual red move-learning artwork. Keep four known moves together and the new move in its separate bottom row. Show Korean type badges, PP, category, power, accuracy and the selected move description within the original regions. Provide the original Back area and keyboard/mouse selection. Keep battle and deferred-learning choice policies.

## Original evidence

Pinned pret/pokeheartgold e1d5a4606640e31c44d36714ad0b5cdd9c8763fd. `asm/unk_02088288.s` `_021039B8` selects summary page 1 as top map19, normal bottom17, learning bottom18. Map10 belongs to page2, not move learning. `asm/unk_0208C3E4.s` `_02104D04` locates four names at x40,y8+32n and the new move at y152, plus power/accuracy/description windows. `asm/unk_0208B1AC.s` and `unk_02077678.s` identify category icons and shared sprite archive8. NARC162 character1/map18 provides the bottom screen. Character20/map21 provides the slide-in description pane at screen x128.

Sources are at https://github.com/pret/pokeheartgold/tree/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd . Visual research also inspected original HGSS screen captures. Original English assets and coordinates support the layout. Korean text uses the existing localized catalogue and Galmuri font, so Korean ROM font rasterization is outside the available evidence.

## Acceptance and verification

- All five selectable rows, details and Back remain inside 512×384 logical pixels at integer scales.
- Known/new selections update description and highlight. Selecting an existing move follows the existing confirmation policy. Selecting the new move or Back follows the existing cancel/give-up policy.
- Busy state blocks mouse and keyboard mutation. Existing battle learning save/queue behavior remains covered by current tests.
- Render the production component with bundled fonts/artwork for existing and new selections, long Korean descriptions and the complete battle shell. Review screenshots, run focused presentation tests and a Release build, then install/relaunch the updated app.
- Update the current battle-learning spec to supersede the old map10 claim and record evidence.

In battle, replacement uses the existing 512×768 dual canvas for the original-style top Pokémon information and bottom move selection. The learning view is anchored at the top and drawn above the underlying command screen. Outside battle, the current 512×384 canvas shows the move selection surface.

## Verification results

- Eleven focused presentation tests in three suites passed, covering dialogue/replacement/give-up state flow, bounds of the five rows/details/Back, both battle and deferred-learning native key routing, and seven visual fixtures.
- Native AppKit fixtures include existing move selection, new move selection, Take Down's longer Korean description, and the complete 532×816 battle shell. Attaching fixtures to hidden NSWindows resolved a stale offscreen capture on the new-move selection. Reviewed final captures at `build/ux-review/hgss-move-learning/forget-{battle,takedown,new-move,move}.png`.
- Release app build passed. Verified original asset inclusion, installed executable hash equality and launch. No real game commands were executed for visual QA. Computer Use stayed stopped.
- Impeccable detector returned `[]`. `git diff --check` passed. Logs are `/tmp/pokeailday-move-layout-tests-final.log` and `/tmp/pokeailday-move-layout-release.log`.
- Layout and category artwork come from the original source. Korean type lettering uses the existing Galmuri font and authored localized badge backgrounds. Exact Korean ROM glyphs and literal Korean message wording have not been authenticated.

## Spacing follow-up

The user's capture showed crowded type/name spacing and text touching the detail dividers. Increase the type/name gap to 12 logical pixels, inset row lettering by 6 pixels vertically, keep 16 pixels at the right edge, center the category image within its row, and inset the description to x280,y168 with a 216×144 viewport and 3-pixel line spacing. Keep the original background artwork and row boundaries. Recheck the existing move/new move/Take Down/complete-shell visual fixtures and focused keyboard tests.

Spacing verification: all 11 focused tests passed again. Reviewed the new captures at `build/ux-review/hgss-move-learning-spacing/`, including Take Down and the new-move selection. Release build and `git diff --check` passed, detector returned `[]`, and the matching executable was installed and relaunched. Logs: `/tmp/pokeailday-learning-spacing-{tests,build}.log`.

## Detail-pane transparent border correction

The exported BG5 pane incorrectly forced palette index0 opaque, exposing green outside the rounded lower-left corner and bottom edge. Preserve index0 transparency for map21 while keeping the base maps opaque. Add a bundled-PNG regression assertion for transparent outside pixels and opaque border/interior pixels.

Transparent-border verification: the two targeted visual/alpha regression tests passed. The exported pane contains zero opaque green filler pixels. Reviewed `build/ux-review/hgss-move-learning-transparency/forget-takedown.png`. Release build passed and the installed pane asset matches the regenerated source hash. App relaunched. Logs: `/tmp/pokeailday-learning-transparency-{tests,build}.log`.
