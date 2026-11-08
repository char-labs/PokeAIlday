# HGSS status dialogue verification

## Source and scope

Compared pinned pret/pokeheartgold e1d5a4606640e31c44d36714ad0b5cdd9c8763fd status subscripts, controller gates, Swagger/Flatter effect scripts and msg0197. The public message bank is en_US; Korean text is semantic localization and is not verified Korean-ROM transcription. This is a status-result/turn-flow repair, not an exhaustive original-game parity certification.

## Native evidence

Isolated bundle `com.pokeailday.macos.statusdialogueqa`, separate save folder; the real save was not replaced. Controlled Lv30 Ivysaur/Poison Powder versus Lv30 Snorlax/Splash. Evidence lives under `build/ux-review/status-dialogue/` (ignored build artifacts).

- `repeat-used.png` and `repeat-reason.png`: already-poisoned target gets the attempted move page and separate named reason; no successful Poison Powder animation.
- `repeat-opponent.png`, `repeat-residual.png`, `repeat-next-menu.png`: Enter advances to exactly one opponent action, poison damage and command screen without navigating to the party picker.
- `repeat-persisted-result.json`: PP35→34, opponent Splash40→39, poison remains, HP220→193, battle remains active. Reopening dialogue does not spend another turn.
- `success-used.png`: healthy target has no premature poison badge during the move animation.
- `success-result.png`: named poison-success page and poison badge appear together.
- `success-persisted-result.json`: status committed once and PP35→34.

## Checks

Results are recorded after final verification in the matching implementation plan. Earlier full-test attempt encountered a shared Xcode build database lock while Release compilation was running; it was restarted sequentially. The initial Domain run's sole failure was the old opponent message expectation missing the newly source-correct wild prefix; the expectation was updated. Neither failed attempt is counted as a successful check.


Final checks: `make macos-test` passed all seven schemes: runtime16, window2, Domain246, token15, Presentation403 (including934 move/actor render receipts), updates8 and notifications5. Additional final Domain run passed248 tests after contact-Synchronize/Levitate corrections and the two added regressions. `git diff --check` and changed status-doc links passed. `make layout-check` failed because the pre-existing ignored root `Projects/` folder violates the layout guard; that unrelated folder was preserved.
