# Pixel game panel implementation

Spec: [pixel game panel](../specs/2026-11-04-pixel-game-panel.md).

1. Preserve the HGSS canvas and implement a shared pixel shell.
2. Replace `.popover` with a lifecycle-managed borderless panel presenter; add pure placement logic.
3. Keep navigation and dismissal binding, remove duplicate internal close controls.
4. Add placement coverage and offscreen shell fixtures; build without production app launch.
5. Inspect once, correct material defects in a batch if necessary, record validation and remaining interactive checks.

## Result

Implemented the shared shell and the borderless presenter, including event/observer cleanup, binding-driven dismissal and screen-relative placement. Removed duplicate internal close controls while preserving navigation and game policies.

Verification: `make macos-test` passed 53 tests (26 domain, 5 token tracking, 22 presentation). The presentation suite includes three placement tests and offscreen full-shell party/shop fixtures at 532×432. A final presentation rerun passed after enforcing separate fixed title/canvas regions. The first inspection exposed shop/title overlap and the correction was included in that confirmation pass. Xcode production build passed; the production app was never launched. Impeccable detector returned no findings for the new shell and presenter (not a substitute for native interaction testing). Live keyboard focus, click dismissal and multi-monitor interaction remain manual checks.
