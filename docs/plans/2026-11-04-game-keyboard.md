# Game keyboard implementation

Spec: [game keyboard controls](../specs/2026-11-04-game-keyboard.md).

1. Add window-scoped keyboard decoding, priority routing and bounded grid navigation.
2. Wire root menu/party/battle, item browsing, summary and learning overlays to existing actions and enabled checks.
3. Add compact shell guidance and an accessible help overlay without changing the game canvas.
4. Test routing, key-repeat, disabled states and layout; build without launching the app, then record evidence.

## Result and verification

Implemented a panel-local router with priority for help/learning/item overlays, physical key decoding, grid selection, action-repeat suppression, text-input pass-through and disabled-handler checks. Menu, party, battle, item browsing, detail tabs and learning use existing actions. The shell adds concise hints and an offscreen-rendered help panel. Disabled fight/flee entries cannot trap directional navigation. Mouse entry points and keyboard selection share visual state.

Verified the macOS suites (26 domain and 5 token tracking tests, 31 presentation tests including decoding, grid, disabled commands, overlay priority, repeats and help layout; 62 tests across the verified suites). Production Xcode build, documentation formatting and whitespace checks passed. The application itself was not launched; event delivery, OS focus, Full Keyboard Access and VoiceOver have not been tested interactively. Offscreen fixtures use illustrative data and do not establish end-to-end command delivery.

User-facing documentation is maintained in the [macOS controls guide](../guides/macos-controls.md), linked from the repository README and documentation index.
