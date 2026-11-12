# Party defeat / blackout QA

[Spec](../archive/specs/2026-11-09-hgss-blackout.md).

## Source analysis

Pinned pret/pokeheartgold e1d5a4606640e31c44d36714ad0b5cdd9c8763fd:

- sub0005 BattleLose: message36(no usable party), PayPrizeMoney→34(wild panic)/35(trainer payment) if nonzero,38(ellipsis), DF0,37(blackout), DF1.
- `BtlCmd_223`→`ov12_022645C8`→BattleIOCmd67→`ov12_0225B454`→`ov12_02260D84`: DF0 blends scene/Pokepic palettes to0xFFFF with coefficient0...16; DF1 blends remaining dialogue/subscreen palettes. Dialogue stays readable between passes. Source name “blackout” does not justify substituting a black radial vignette.
- battle_system.c `CalcMoneyLoss`: highest party level×4×[2,4,6,9,12,16,20,25,30][min(badges,8)], capped at wallet.
- blackout.c: HealParty, white main screen, text window(4,5),25×15 tiles, centered multiline rescue text; eight-frame fade-in/acknowledgement/fade-out to black; restore overworld and queue center/mom script.

Battle source WaitButtonABTime30 can time out or accept A/B/touch. This app retains readable, manually acknowledged dialogue pages from its existing Enter/click UX; only transition phases auto-advance. B/Esc also acknowledges defeat pages. Dialogue wait timing is therefore an intentional adaptation.

Current app has no field maps, player-name profile or last-center warp. Recovery narrative/confirmation replace that overworld segment. No sound, nurse sprites or movement map are claimed. Korean copy is semantic localization using the user's blackout phrase; not certified Korean ROM text.

## Tests and render evidence

- PetDomain271 tests passed, including7 new tests: all badge factors/money caps; wild/gym ordered defeat and all-party HP/status/PP recovery; healthy reserve still switches; zero wallet skips payment page; recoil simultaneous KO without victory/XP/badge; last entrant hazard KO; Transform restores original moves/stats before healing.
- GameSyncClientTests21 tests passed, including defeat transaction test covering both normal save and deterministic write failure. Queue stays unpublished on failure; retry cannot replay money loss; playback/repeated command leaves committed state unchanged. No duplicate recovery fragments appended after the recovery screen.
- Targeted presentation3 tests passed: DF0/DF1 separate palette coefficients; field fade/input semantics; reduced motion;18 renders including both battle and rescue/recovery panel sizes.
- Render evidence in `build/ux-review/blackout/render-*.png`: inspected blackout, half exit fade and rescue page. White backdrop, readable original dialogue box, unframed centered rescue text and black subscreen match source-shaped layout.
- `git diff --check` passed. Impeccable regex-only Swift scan cannot establish browser contrast/element metrics; native rendered pixels inspected instead.

## Native automation limitation

Release build succeeded. Isolated QA fixtures prepared in `build/ux-review/blackout/wild-fixture.json` and app-specific QA save folders only. Real profile was never replaced.

Orca Computer Use reported `permission_denied` / visible window but no AX window. Permissions query reported Accessibility and Screenshots granted. Verified app alive and idle on main run loop; restarted QA once, tried known working QA identity and window restoration without changing TCC. Alternate CUA lookup reported `cgWindowNotFound`. No permission toggles or user-save mutation were attempted. Native click-through wild/gym defeat→recovery→retry remains **unverified**; renderer screenshots are not represented as native E2E screenshots.

Full `make macos-test` passed all7 schemes:734 tests, including412 presentation tests and467 moves rendered for both actors. Final copy/input changes rechecked with7 defeat-domain and3 presentation tests; later healed-party routing compiled and its3 presentation tests passed. Logs `/tmp/blackout-full-macos.log`, `/tmp/blackout-final-domain.log`, `/tmp/blackout-route-presentation.log`.

Final Release `/tmp/blackout-route-release.log` succeeded. Installed `~/Applications/PokeAIlday.app`, executable and PetDomain framework SHA256 match Release products, deep strict codesign verification passed. Process38435 launched. Final QA retry after XCTest exited still reported AX window lookup failure.

## 2026-11-09 follow-up

[Current follow-up evidence](2026-11-09-battle-follow-ups.md) supersedes the old native blockers/coverage gaps and historical missing-task lists where explicitly stated. Original-frame parity remains unclaimed.
