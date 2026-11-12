> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# HGSS local party defeat and recovery

Status: Verified within the documented local-app scope on2026-11-09; approved by user's request to research and implement original-style total-party defeat.

Observed: wild defeat silently restores party with a 10% money loss, gym defeat leaves party fainted. Neither emits final faint/defeat pages, a blackout transition, or a recovery flow. Preserve unrelated uncommitted changes.

## Behavior and motion

After the last usable party member faints, emit final faint once, no-usable-Pokemon page, positive money-loss page (wild panic / trainer payment), ellipsis, battle palette transition, `눈앞이 깜깜해졌다!`, transition into recovery narrative, recovery confirmation. Keep each meaningful page input-driven (Enter/click, or B/Esc as the original A/B acknowledgement); timed transitions auto-advance and lock input. Original source DF0 blends scene palettes to RGB555 white with coefficients0...16 while leaving dialogue readable; DF1 blends remaining dialogue/touch-screen palettes after blackout text. Reproduce those two stages rather than inventing a radial black vignette. Recovery narrative uses source white screen/window at DS(32,40),200×120, then eight-frame fade to black on acknowledgement and recovery confirmation. Respect reduced motion with instant palette changes and no flashing pulses. No audio assets.

Compute HGSS money loss = highest party level ×4 × badge factor [2,4,6,9,12,16,20,25,30], cap badge index8 and loss at current money. Apply to wild and gym defeats exactly once. No XP, victory cash, badge or new encounter on defeat, including simultaneous KO with no usable party. With a healthy reserve, wait for the user to select a member per [manual faint replacement](2026-11-09-manual-faint-replacement.md); do not blackout or grant an extra opponent action. Clear battle/temporary forms, restore every party member's HP/status/PP and battle substitute once within the existing atomic local save transaction. Heal after restoring temporary forms so original moves/maxHP return first. Playback snapshots remain fainted until recovery page. Aborting/relaunching the cosmetic flow retains committed healed state and cannot charge again. Free-rest cooldown and growth unchanged.

App adaptation: no field world/player-name profile/last-center warp exists. Use `더 이상 싸울 수 있는 포켓몬이 없다!` and nameless Korean narrative; retain existing battle panel instead of adding fake field navigation/nested modals. After acknowledging recovery, open the healed party list so normal gameplay/menu/retry is available. Korean phrases beyond the user-specified blackout sentence are semantic localizations, not certified Korean ROM transcriptions. No trainer defeat portrait or walkable center introduced.

## Evidence and acceptance

Pinned pret/pokeheartgold e1d5a4606640e31c44d36714ad0b5cdd9c8763fd: sub0005 BattleLose messages36/34/35/38/37, commandDF→battle IO67→ov12_02260D84, CalcMoneyLoss in battle_system.c, Task_Blackout in blackout.c. Validate wild/gym/recoil/entry-hazard/simultaneous KO, healthy reserve, loss caps, restoration, no duplicate commands/save failures; timeline stages/rendered pixels; isolated native wild/gym E2E, fresh build and screenshots. Original palette order/timing is implemented in current renderer; not a complete original overworld engine.

Implementation complete with automated/render evidence in [QA](../../qa/2026-11-09-hgss-blackout.md). The initial run lacked native click-through evidence due window/AX lookup failure; the follow-up below supersedes that limitation.

2026-11-09 follow-up status: Verified within the documented local-app scope. Native wild/gym defeat and recovery plus gym retry now observed in an isolated Debug profile. [Evidence and limits](../../qa/2026-11-09-battle-follow-ups.md) supersede the earlier native-window blocker; wild re-encounter is not separately exercised.
