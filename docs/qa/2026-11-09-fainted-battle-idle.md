# Fainted battle / healthy representative QA

[Spec](../specs/2026-11-09-fainted-battle-idle.md)

## Diagnosis and source

The old resting constructor recreated a zero-HP actor/HUD at full visibility, and the prompt asked it for an action. Desktop dance depended only on agent activity. HGSS sub0006 withdraws body then HUD; sub0231 shows the selection/send-out sequence. The user's later request intentionally replaces manual faint selection with an automatic next-healthy representative/battle switch; this is a product policy, not original-game party-choice parity.

Opponent KO reproduced in isolated native UI: after Swift, the HP0 Rattata body vanished while the attack message remained (`native-before-faint-blank.png`); advancing to its faint page brought it back (`native-before-faint-phase-0.png`). This visibility reversal contributed to the perceived stutter. Relative17ms sleeps also added render overhead to every faint frame. A remaining Release-only UI transition was observed after initial pure-frame tests, so final playback explicitly publishes its settled frame and associates displayed frames with the current receipt. Experience animation uses the resting visibility policy rather than bringing an HP0 HUD back.

## Automated evidence

- PetDomain:290 tests passed, including6 new healthy fallback cases: second survivor, skip/wrap, entry-hazard KO chain, all-party blackout, simultaneous KO with next gym opponent, simultaneous final KO choosing a healthy representative after victory.
- Runtime: initial24 tests passed, including startup pending-faint reconciliation saved once, no opponent PP cost, and no replay after reopening. Result pages retain the final battle actor even if the representative changes after simultaneous KO.
- Presentation:29 targeted tests passed (idle/dialogue/faint/battle/entry/switch). Five new dialogue tests cover attack/effect→faint→experience continuity, multi-hit preview/settlement, both identities, reduced motion, and pixel-identical stage images across KO result→faint frame0. Four resting tests cover queue completion/reopened entrance, no global impact suppression, HUD order and native512×384 rendering.
- Renderer evidence: `build/ux-review/fainted-idle/render-*.png`.

## Native evidence

QA uses `com.pokeailday.macos.faintedqa` with fixtures only. Real save never replaced. Explicit observed panel window IDs were necessary for Orca actions; using the floating desktop window can select a different window and produce stale AX indexes.

- `native-fainted-battle.png`: HP0 Pidgey and HUD stay withdrawn in reopened replacement screen; faint-result prompt remains. Desktop gray stationary/faint badge observed before the automatic fallback policy superseded keep-selection behavior.
- `native-auto-fallback-faint.png`: loading saved Pidgey HP0 automatically selected slot2 Ivysaur HP25/72 as representative. Opponent Splash PP40 remained40 and pending-switch cleared. Desktop showed healthy Ivysaur while the faint receipt was read.
- `native-auto-sendout-*.png`: acknowledge faint page→send-out/entry→command screen, no manual Pokemon selection and no added opponent action or healing. Frame6 shows Ivysaur HP25/72.

Debug diagnostic app/logs are local artifacts only; temporary logging was removed from source. Precise on-screen FPS was not instrumented; phase/frame regression tests do not certify every original-game frame.

## Final verification

- Final runtime24 tests passed including repaired-save retry: an unsupported save is not overwritten; once replaced with a valid pending-faint save, retry promotes the survivor once without spending opponent PP. Log `/tmp/faint-retry-runtime.log`.
- Final targeted presentation29 tests passed after settled-frame publication and receipt-ID frame ownership (`/tmp/faint-coherent-presentation.log`). Faint/experience completion explicitly keeps withdrawn body/HUD state. Temporary diagnostic logging was removed before final Release.
- Native Release verification succeeded with the QA window restored to foreground. Background ScreenCaptureKit captures occasionally returned stale/black pixels; those captures are not used as final evidence. `native-coherent-ko-before-faint.png` shows the HP0 opponent still present on the attack result page; `native-coherent-faint-0.png` shows its actual withdrawal; `native-coherent-faint-4.png` shows body/HUD fully absent; `native-coherent-experience-end.png` keeps them absent through experience. Result pages advance to the next-encounter waiting screen (`native-coherent-result-1.png`).
- Final Release `/tmp/faint-final-install-build.log` succeeded. Installed `~/Applications/PokeAIlday.app`, deep strict codesign verified, executable and PetDomain framework SHA256 matched the Release product, process90076 launched. Real save was never replaced by a QA fixture. No commit/push requested for this slice.
- Existing concurrent edits to HGSSBattleScene, HGSSOriginalMoveEffects, frame-reference sources/docs were preserved. Build uses the current checkout; this work does not claim authorship of those changes.
- `git diff --check` and changed-document link checks passed. Impeccable Swift regex-only scan ran; it does not establish browser element/contrast metrics. No objective live-display FPS benchmark or complete original-frame equivalence is claimed.
