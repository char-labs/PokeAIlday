# Battle follow-up verification — 2026-11-09

Scope: user requested blackout E2E, switch exception E2E and remaining move-animation work. Onboarding/accessibility follow-up is explicitly excluded. No commit, push or distribution performed.

## Environment

Fresh Debug app build from this checkout. Separate bundle ID `com.pokeailday.macos.followupqa`, saves only under its own Application Support directory. Canonical `PokeAIlday/local-v1` was not replaced. Fixtures use deterministic local battle state; normal app controls execute the commands and playback. No test flags or QA commands added to the shipping app.

Orca's default window selection sometimes chose the desktop pet rather than the game panel. Opening the pet and using the returned game-panel window ID enabled native interaction. `list-windows` sometimes returned an empty array even when `get-app-state` captured a usable window. The older AX blocker is not a current blanket blocker. A closed panel was reopened through the pet, without resetting the pending dialogue.

Local screenshots, action trees, fixtures and saved outcomes: `build/ux-review/followup/` (ignored). These artifacts are local evidence, not committed files.

## Actual native flows

| Flow | Observed outcome | Evidence files |
| --- | --- | --- |
| Wild defeat | Last faint, no usable party, money-loss page, palette transition, rescue/recovery, healed party list | `wild-01.png` through `wild-10.png`, `wild-after.json` |
| Gym defeat and retry | Trainer payment, white scene with readable blackout text, rescue/recovery, healed party, badge case and new Brock challenge | `gym-payment.png`, `gym-blackout.png`, `gym-rescue.png`, `gym-healed-party.png`, `gym-retry-ready.png`, `gym-after-retry.json` |
| Baton Pass | Move, replacement request, Squirtle's ball entry, command return; opponent Splash PP40→39, pending switch cleared | `baton-own-move.png`, `baton-choice.png`, `baton-select.png`, `baton-ready.png`, `baton-after.json` |
| Gym forced switch | Snorlax Roar, outgoing Bulbasaur exits, Squirtle enters, command return; Roar PP20→19 | `forced-gym-roar.png`, `forced-gym-result.png`, `forced-gym-exit.png`, `forced-gym-ready.png`, `forced-after.json` |
| Gym opponent replacement | First Geodude faints; next Geodude enters through a ball, command return; remaining opponent list empty | `gym-next-faint.png`, `gym-next-after-xp.png`, `gym-next-ready.png`, `gym-next-after.json` |

Both defeat fixtures start with money5000 and a highest-level30 party. Saved money is4760, HP restored to67/67, battle cleared before replay completes. Gym retry retains4760. This validates single charge/recovery and subsequent gameplay; wild re-encounter is not separately exercised. Full badge factors, all-party status/PP, rollback, duplicate input, recoil/hazards and temporary-form restoration remain covered by the domain/runtime tests.

Baton Pass exposed a UI bug: `awaitsPlayerSwitch` also describes healthy Baton Pass replacement, while the picker used it to claim the active Pokemon fainted. The header now uses actual active HP for that claim. Mandatory selection, cancellation rules and combat behavior are unchanged. A regression covers healthy mandatory, fainted mandatory and voluntary selection. Scope fits the existing approved switch spec.

## Automated and build evidence

- Baseline `make macos-test`: all seven schemes passed,734 tests (21+2+271+15+412+8+5). `/tmp/followup-macos-test.log`.
- All467 moves rendered for both actors; selected-frame PNGs and manifest in `/tmp/hgss-all-move-renderer-smoke`. Rendering is not original-frame comparison.
- After the picker fix: `GymBattlePresentationTests`,4 tests passed. `/tmp/followup-picker-tests.log`.
- After stronger unsupported-operation checks and supplying actor/target species IDs: `HGSSOriginalMovePlaybackTests`,8 tests passed, including1,868 contexts. `/tmp/followup-playback-tests.log`. The check rejects all `Unimplemented` and `is unsupported` diagnostics rather than only native visual tasks. Cry timing metadata is supplied without enabling audio.
- Initial and final Debug app builds passed. `/tmp/followup-app-build.log`, `/tmp/followup-final-build.log`. Native scenario captures above used the initial build; final picker-copy check is recorded separately below. No new Release build or canonical app installation claimed.

## Move-animation audit and remaining acceptance

Current receipts have no unsupported-operation diagnostics in the1,868 tested contexts. Actual current implementation includes native/2D task tracks, raster/window tracks, clone distortion/palette and per-pixel depth/polygonID compositing. Older lists saying these entire systems are absent are historical and superseded. This does not establish visual equivalence for every branch/species.

After supplying species IDs, remaining non-capacity diagnostics are:

- 1,754 contexts: Pokemon clone palette snapshot not frame-validated.
- 216 contexts: background transition phase not frame-validated.
- 4 contexts: sprite task8 palette/main-queue ordering not frame-validated.
- 4 contexts: Role Play receipt preflight lacks the target's actor-facing Y-offset. The scene supplies this from picture metadata; this diagnostic alone is not evidence of a missing runtime task.

Source pool exhaustion is reported separately and is not reclassified as an unimplemented command. The pinned original `overlay_07.s` was fetched for source inspection under the ignored evidence folder. Source inspection and self-rendering cannot supply original gameplay frames. Full original-video/emulator comparison for467 moves, both sides and hit/miss/immune/multi-hit/self-target contexts remains open; no such reference-frame set is present in this checkout. Audio remains explicitly deferred by the2026-11-08 decision.

## Final picker verification

The final Debug app was copied to a freshly signed isolated QA bundle. A saved healthy Baton Pass replacement fixture shows `교대할 포켓몬을 선택하세요` in both the native accessibility tree and inspected screenshot `final-picker-confirmed.png`. This final copy check uses a pending-switch fixture; the full Baton Pass execution above used the initial build. QA app stopped after verification.

[Item3 implementation follow-up](2026-11-09-move-visual-audit.md) records subsequent temporary-form artwork/coordinate corrections; the earlier native-flow evidence above remains applicable.
