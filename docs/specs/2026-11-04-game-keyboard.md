# Game keyboard controls

User guide: [macOS controls](../guides/macos-controls.md).

User-requested extension of the existing game panel. Preserve mouse controls, fixed HGSS canvas and server authority. Mode: Operate; incumbent HGSS design remains authoritative.

- Keyboard routing is local to the visible key game panel; no global keyboard monitor/hotkey. Text editing and unrelated system modifier combinations pass through unchanged. Physical key codes support the same controls with Korean input selected.
- Arrows move a visible cursor in two-column party/menu/item/command grids; Enter/Space activate it. Numbers 1–6 select a slot without executing purchases or discarding moves. Empty slots and invalid indices are ignored.
- Command+1…6 open party/battle/bag/shop/badges/account. M opens the menu. B/Escape return from the current nested screen; Escape closes the panel at the top-level menu. The game shell exposes a keyboard-help button and `?`/F1 help.
- Item confirmation focus and background isolation are extended by the [item-action UX spec](../archive/specs/2026-11-06-item-action-ux.md).
- Shop left/right paging and party Return focus are extended by the [shop and party keyboard spec](../archive/specs/2026-11-11-shop-party-keyboard.md).
- Items: arrows/numbers select; first Enter opens the action panel, second Enter invokes its enabled action. Escape closes action/notice first, then returns. Brackets/Page Up/Down page, Tab/Shift+Tab switch bag pockets. Shop retains its existing all-item list. Disabled/empty actions never execute.
- Party: arrows/numbers select, Enter opens details. Details: left/right switch tabs, A selects representative pet when allowed, H opens recovery, B/Escape return. Learning overlay owns input first; arrows/numbers select an existing move, Enter opens its forget confirmation, and a separate Yes commits it. B/Escape returns to the preceding learning step or postpones the initial offer. Learning is deferred until battle and its receipts finish. Declining the new move stays an explicit button action.
- Battle: arrows/numbers select commands/moves; Enter follows the same enabled predicates as mouse actions (HP, PP, support, network state, playback). Escape returns from move/bag menus; it never flees a battle or grants a victory.
- Root screen changes must not bypass pending learning, a roster-release confirmation or in-flight commands. Standard Tab navigation remains for auxiliary account/badge/recovery controls. No shortcut automatically signs in, resolves conflicts, releases a Pokémon or declines a move.
- Activation key-repeat is consumed without executing again. Child overlays have routing precedence. Visible cursor styling follows the same selection as mouse interaction. Help may be opened/closed during network work, but gameplay keys cannot bypass disabled controls.

Verification: pure key decoding/grid tests, router precedence/repeat/disabled tests, offscreen help layout, macOS tests and production build. Do not launch the production application; live focus/VoiceOver remain manual verification items.
