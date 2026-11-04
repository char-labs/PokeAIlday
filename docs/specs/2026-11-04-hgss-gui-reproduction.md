# HGSS GUI reproduction

The user requested reproduction of HeartGold's actual GUI rather than a generic pixel theme. This supersedes earlier visual direction where it conflicts. The existing server authority and gameplay policies remain applicable.

## Reference and implementation

- Party reference: https://x.com/no_dupes/status/1811481107184967771 — aqua background, staggered two-column party, green slots, red selection outline, dark HP tracks, white prompt with gold border, blue return action.
- Summary reference: https://guidestrats.com/pokemon-hgss-kings-rock/ — coral frame, slate labels, pale values, Pokémon pane on the right.
- Nintendo manual: https://csassets.nintendo.com/noaext/image/private/t_KA_PDF/DS_Pokemon_HeartGold
- Korean pixel typography: Galmuri 2.39.2, bundled with its OFL license.

The single-screen popover keeps the DS 256:192 ratio at 512×384 points. Party, summary, bag and shop reuse stepped frames, pixel typography and blue action controls. Menu navigation is collapsible to preserve space for six party members. The summary preserves status, calculated statistics, moves and representative-pet controls. Bag and shop retain server-provided availability and item targeting; no client-side policy is added for visual reasons.

## Verification boundary

Build and automated tests verify integration. The macOS application must not be launched for this work, as requested by the user. Therefore rendered visual equivalence has not been verified. Existing battle sprites remain in use instead of importing the original party miniature sprites. Bag/shop currently adapt the shared visual language rather than reproduce every original screen pixel. These limitations must not be described as an exact pixel-for-pixel copy.
