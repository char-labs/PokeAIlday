> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Battle level-up and move learning

> Status: Verified
> Last verified against code: 2026-11-10
> Owner: Product owner
> Related plan: [implementation checklist](../plans/2026-11-10-battle-move-learning.md)

## Intent

The user requests HeartGold-style level-up and move learning inside the battle UI after a KO. Preserve the already committed XP, save and reward rules. Do not touch the web localization work or wild level tuning in progress.

## Behavior

- A KO receipt orders experience, each level-up, six stat increases, six current values, then that level's moves before the next level/opponent/victory/exit.
- Learning is a blocking battle receipt. A normal advance, menu navigation or duplicate command cannot skip a pending choice.
- Fewer than four moves: learn directly, show the committed result. Four moves: invitation, capacity explanation, Yes/No, original five-row summary, then forget/learn messages. No extra replacement confirmation. Cancelling enters give-up confirmation; declining returns to the invitation.
- Support multiple moves/levels and benched XP recipients. Choices persist before success text is displayed. A failed save leaves the decision available. Capture/escape do not create learning rewards.
- Existing outside-battle deferred learning remains available. Saved pending moves survive restart through the existing learning queue; ephemeral battle playback is not added to the save format.

## Original evidence and limits

Pinned upstream `pret/pokeheartgold` at `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`: `src/battle/battle_command.c` GetExpTask states, `files/msgdata/msg/msg_0197.json` IDs 3,4,1178–1192, and the summary application source. The earlier map10 layout was found to belong to the ribbons tab and is superseded by the [correct move-screen layout](2026-11-11-hgss-move-learning-ui.md), using learning map18, top map19 and detail map21. Level-up summary has delta and total pages; move replacement commits without another Yes/No prompt. The repo contains verified English original messages, not an authenticated Korean message bank. Korean text uses the existing localized names and particle helpers; exact Korean-ROM wording, typography and audio parity must not be claimed without a Korean original capture.

## Verification

Focused domain ordering and choice authorization tests; runtime queue/save/error tests; presentation state-machine and 512×768 visual fixtures. Run affected domain/runtime/presentation tests and app build. Update [current local game rules](../../domain/local-single-player.md) and the previous [XP exit spec](2026-11-09-battle-experience-exit.md).

## Verification evidence

[QA report](../../qa/2026-11-10-battle-move-learning.md): domain 310, presentation 20 and runtime 29 tests passed; native isolated-profile learning/replacement verified. Korean-ROM literal and audiovisual parity remain explicitly uncertified.
