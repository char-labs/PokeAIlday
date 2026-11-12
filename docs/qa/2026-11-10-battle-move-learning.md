# Battle learning verification

## Original reference

Pinned [GetExpTask](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/src/battle/battle_command.c) and [message bank 197](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/files/msgdata/msg/msg_0197.json). Confirmed stat-delta/stat-total pages, automatic free-slot learning, four-move offer, summary selection, give-up confirmation, and separate replacement completion messages. Existing summary map10 artwork is reused. The available source text is English. Korean-ROM literal wording, exact font rasterization, audio and frame-perfect animation parity are not certified by this change.

## Automated checks

- Full PetDomain: 310 tests in 60 suites passed (`/tmp/pokeailday-learning-final-domain.log`).
- Focused PetPresentation: 20 tests in 5 suites passed (`/tmp/pokeailday-learning-final-presentation.log`): learning flow, receipts, battle flow, XP/exit and visual fixtures.
- Full GameSyncClientTests: 29 tests in 14 suites passed (`/tmp/pokeailday-learning-final-runtime.log`). Covers wild and continuing-gym learning, free slots and full move sets, blocked advances/commands, invalid recipient, duplicate resolution, actual failed save and retry, PP preservation, multiple pending moves, and persisted results.
- PokeAIlday Debug build: see `/tmp/pokeailday-learning-final-app.log`.
- `git diff --check` passed. Unrelated web localization and the preceding wild-level change were preserved.

## Visible checks

AppKit-hosted 512×384 logical-pixel captures (Retina pixels can be 2×) are in `/tmp/pokeailday-battle-learning-visuals`: stat increases, totals, invitation over the battlefield, and five-row replacement summary. Native hosting is necessary because ImageRenderer renders the keyboard's NSView registration as an unsupported-view marker.

A separate `com.pokeailday.macos.battlelearningqa` app/profile used a deterministic Bulbasaur5 versus Rattata100, with a one-HP opponent and a deterministic KO move. Native actions verified experience, level6 message, six stat increases, totals, continued experience, level7 message, invitation/capacity/Yes-No, summary selection, and the separate forget/and/learned messages. Growl was replaced by Leech Seed without leaving the battle surface. The real profile's save hash was unchanged throughout.

Native review found that an intermediate-level HUD and summary could show final-level HP/level. Follow-up snapshots now use each displayed level's stats/HP, and the summary receives the step's level override; domain regression assertions and final checks cover this refinement. The existing battle canvas is 512×768 logical pixels, as confirmed by the native screenshot; the old 266×408 claim in the domain document was stale and has been corrected without resizing the implementation.

## Scope limits

The existing ephemeral receipt queue is not serialized. Reopening retains committed XP and pending learning, but does not replay a previous battle's text. No server, reward, save-schema or evolution policy changes were made. Existing CLI-triggered outside-battle learning keeps its deferred-learning flow. No full renderer corpus rerun or new audio parity certification was attempted for this change.

## Installed test build

Final Debug build succeeded. The installed `~/Applications/PokeAIlday.app` executable matches the build hash, passed deep signature verification and was relaunched. The real save matched its pre-QA hash before installation. The temporary QA app was stopped, deregistered and moved to Trash.

## Subsequent UI correction

The earlier map10 artwork claim was incorrect. Source table `_021039B8` identifies map10 as the ribbons page and learning as maps19/18, with description pane21. The [move-learning UI repair](../archive/specs/2026-11-11-hgss-move-learning-ui.md) supersedes those earlier visual captures and adds native replacement-keyboard and complete battle-shell coverage.
