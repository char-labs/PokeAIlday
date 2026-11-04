# HGSS GUI reproduction

The user requested reproduction of HeartGold's actual GUI rather than a generic pixel theme. This supersedes earlier visual direction where it conflicts. The existing server authority and gameplay policies remain applicable.

The spacing, typography and component baseline is [HGSS interface reference system](../design/hgss-interface.md). The [visual audit plan](../plans/2026-11-04-hgss-visual-audit.md) records the correction and verification scope.

## Reference and implementation

- Party reference: https://x.com/no_dupes/status/1811481107184967771 — aqua background, staggered two-column party, green slots, red selection outline, dark HP tracks, white prompt with gold border, blue return action.
- Summary reference: https://guidestrats.com/pokemon-hgss-kings-rock/ — coral frame, slate labels, pale values, Pokémon pane on the right.
- Nintendo manual: https://csassets.nintendo.com/noaext/image/private/t_KA_PDF/DS_Pokemon_HeartGold
- Korean pixel typography: Galmuri 2.39.2, bundled with its OFL license.

The single-screen popover keeps the DS 256:192 ratio at 512×384 points. Party, summary, bag and shop reuse stepped frames, pixel typography and blue action controls. Menu navigation is collapsible to preserve space for six party members. The summary preserves status, calculated statistics, moves and representative-pet controls. Bag and shop retain server-provided availability and item targeting; no client-side policy is added for visual reasons.

## Bag and shop extension

The approved reproduction scope now includes the original HGSS touch-screen bag layout: pocket strip, two columns of three beveled slots, red/white selection outline, dotted empty slots, triangular paging controls and page count. The medicine and ball pocket glyphs are redrawn in blue/white on an integer pixel grid from the reference strip; the existing PP category is retained as a third supported tab rather than inventing unsupported game systems.

- Bag reference: https://guidestrats.com/pokemon-hgss-apricorn-box/ (Key Items pocket screenshot).
- HGSS shop grid reference: https://guidestrats.com/pokemon-hgss-pokeathlon/ (Athlete Shop prize exchange).
- Shared original shop implementation: https://github.com/pret/pokeheartgold/blob/master/src/overlay_03/shop_menu.c — normal marts and Pokéathlon shops share the six-slot windows, item description path and graphics loading. This supports reusing the referenced shop grid for the normal mart; it does not imply that every currency or purchase dialog is identical.
- Pocket icons: https://archives.bulbagarden.net/wiki/Category:HeartGold_and_SoulSilver_Bag_pocket_sprites

The shop uses the blue HGSS shop grid with server prices and wallet balance and pages through all offers without a category toolbar. The bag uses the category color with owned quantities. Selecting a slot highlights it and exposes an action/description overlay, preserving full-height slots rather than compressing the grid to insert another footer. Purchase still sends a single server command; selecting a recovery tool still opens server-validated party targeting. Ball items remain usable only during battle. Empty/loading-unavailable data, insufficient funds, locked offers, changing pockets, page changes and inventory depletion must remain usable. Page indices are clamped and selections are cleared when their items disappear. The single-screen port uses this overlay where the original DS could use its other screen.

## Verification boundary

Build and automated tests verify integration. The macOS application must not be launched for this work, as requested by the user. Production components are rendered offscreen from tests, without a window, for manual reference comparison; interactive popover behavior and exact pixel equivalence remain unverified. Existing battle sprites remain in use instead of importing the original party miniature sprites. The bag/shop reproduce the referenced touch-screen grid structure, with the single-screen adaptations above; this must not be described as verified pixel-for-pixel equivalence or reproduction of every Poké Mart dialog.
