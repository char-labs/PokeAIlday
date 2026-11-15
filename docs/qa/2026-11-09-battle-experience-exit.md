# Experience playback and battle exit QA

## Scope

XP formula, participant splitting and the atomic save are unchanged. Receipts now carry recipient snapshots and level-page display levels. Presentation scrolls each level rail to full, holds for12frames, resets, and settles at the committed result. A benched recipient uses a HUD override without replacing the battlefield actor (superseded 2026-11-15: benched recipients now get the message only, as in HGSS; see [spec](../specs/2026-11-15-gym-victory-and-benched-exp.md)). Absolute60Hz clock deadlines replace relative17ms sleeps.

The final automatic receipt fades both battle screens to black over24frames. Result/leader/prize/badge pages remain readable first. Intermediate gym KOs stay in battle. Successful capture retains its hidden captured target through the fade; blackout uses its existing separate sequence. Reduced Motion settles XP and uses a one-frame fade.

## Checks

- `/tmp/battle-motion-final-domain.log`:297 tests /57suites passed, including recipient snapshots, participation, no duplicate awards, and Thrash/Outrage continuation at PP0.
- `/tmp/battle-motion-final-runtime.log`:26 tests /12suites passed. Final wild/gym endings and successful capture queue one exit; failed capture/intermediate gym KO do not. Queued receipts block commands. Dialogue acknowledgement does not grant XP/money again. Existing blackout tests passed.
- `/tmp/battle-motion-final-presentation.log`:13 tests /4suites passed. XP boundaries reach full and hold before reset, initial/final/reduced-motion projections, multi-level announcement HUD, hidden fainted/captured foes, monotonic exit opacity, and rampage selection policy.
- This is targeted coverage, not the complete macOS renderer suite. Shared renderer/source-probe edits from another session were preserved.

## Native observations

Isolated `com.pokeailday.macos.xpexitqa` profile used a deterministic Gyarados23 / Mewtwo100 KO fixture. No real-profile battle actions were taken.

Artifacts under ignored `build/ux-review/xp-exit/`:

- `native-xp-0...4.png`: captured filling rails and23→24 level change with dialogue input disabled. Some background captures omit the lower pane; `native-xp-2.png` shows both panes.
- `native-xp-settled-foreground.png`: after animation, Lv25 and final rail remain while the acknowledgement arrow returns. A later refinement makes each following level-announcement page show its announced intermediate level; its pure presentation test passed.
- `native-fade-0.png`: final victory acknowledgement begins the black overlay across both panes.
- `native-fade-1.png`: automatically returns to the encounter-waiting surface, without another acknowledgement.

The QA fixture makes a large award to expose multiple level rails. It does not change production XP amounts. Original-game frame-exact timing is not claimed.

## Final deliverable

Final Release `/tmp/battle-motion-final-build.log` succeeded. Installed `/Users/yunbeom/Applications/PokeAIlday.app`; deep/strict signature check and build-product hash comparison passed.

- `Contents/MacOS/PokeAIlday: e923b9feda384ccf62107924c35cff05eda62df78e8e093c7572cc3f56fad260`
- `Contents/Frameworks/PetDomain.framework/Versions/A/PetDomain: 9ab6edb8d5b61637cd1ac2f67f4dfe8d58f550182daaea42a603ad9997855438`
