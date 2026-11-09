# Wild entry before Fight — visible-flow correction

## Diagnosis and correction

The user clarified that Intimidate appeared after the first red button on opening the battle screen. The earlier fix correctly resolved abilities before move execution, but still required a separate local `배틀 시작` action after the preview entrance. This QA supersedes the old manual-start flow; it was not evidence of repeated Intimidate after every Fight.

Healthy local pending encounters now run entrance -> atomic start/ability receipts -> commands automatically when the battle surface becomes visible. The preview/start gate stays waiting, so neither mouse nor keyboard can expose the old start button during the first frame. Reopening an interrupted preview completes the pending start. Existing battles never start again. Connection/update/learning/notification decision overlays block entry; their visibility is included in the task key. Existing save guards remain. Local `startBattle` no longer leaves an unacknowledged intro feedback string over the later command prompt when no ability receipt exists.

No damage, PP, turn, XP, gym, domain entry-marker or save-schema policy changed.

## Checks

- `/tmp/wild-entry-isolated-runtime.log`:27 tests /12suites passed, including once-only entry and save/reopen markers, queued-command blocking, and a new no-ability start regression proving no stale intro feedback, no PP consumption and idempotent repeated start.
- Presentation checkpoint:20 tests /3suites (battle timeline, forced-Fight policy and dialogue projection) passed in `/tmp/wild-entry-presentation.log`.
- Release checkpoint `/tmp/wild-entry-build.log` passed and was used for the main native sequence below. Final Apple Silicon build uses isolated `build/wild-entry-verify/DerivedData`; final build evidence is `/tmp/wild-entry-isolated-final-build.log`.
- Another session added a confusion receipt type while this task ran; Tuist regeneration included its new file, and a shared-default DerivedData build-database collision prompted isolated build output. That session's source was preserved, not rewritten or killed.
- Overlay/save-error guards are code-reviewed and existing save-error runtime tests passed; no native failure injection or full macOS renderer suite was performed for this UI-flow correction.

## Native QA

Separate `com.pokeailday.macos.wildentryqa` app/profile. No real-profile battle action or save replacement. Artifacts: ignored `build/ux-review/wild-entry-before-fight/`.

1. Open pet -> menu -> battle only, with no red start/Fight input. Entrance is waiting (`native-auto-entrance.png`); Intimidate then appears automatically (`native-ability-before-any-fight.png`). Save has bothPP40, attack -1 and entry markers.
2. Acknowledge ability -> Fight becomes available (`native-fight-after-ability.png`). Click Fight -> move grid, no Intimidate (`native-fight-opens-moves-only.png`). Cancel and repeat Fight: bothPP40 and attack still -1.
3. Fresh fixture, open battle and immediately close during entrance. Save still pending=true/battle=false. Reopen -> automatic entry receipt (`native-resumed-entry.png`), pending=false/battle=true, bothPP40, attack -1. No removed start button trap.
4. No-ability fixture: opening battle automatically reaches commands with bothPP40 and no receipt. Initial checkpoint `native-no-ability-ready.png` exposed a stale intro-feedback string; the final no-ability runtime regression and feedback cleanup address that prompt.

Final isolated Release native observation: `native-final-no-ability-command-prompt.png` shows entry ending directly at `갸라도스는 무엇을 할까?` with Fight enabled, without a stale intro string or manual-start action. Decision-overlay visibility guards are code-reviewed; no extra native learning-decision/failure-injection coverage is claimed.

## Final checks and installation

`/tmp/wild-entry-isolated-presentation.log`:20 tests /3suites passed against the latest generated project. Together with27runtime tests,47targeted checks passed. Final native Apple Silicon Release succeeded and was installed at `/Users/yunbeom/Applications/PokeAIlday.app`. Deep/strict signature validation and build-product hash comparison passed. No commit or push requested.

- `Contents/MacOS/PokeAIlday: dd88fc81cf1799abfefd4178bd2e1876faea4f8e26918f0410ef4426e2b1a230`
- `Contents/Frameworks/PetDomain.framework/Versions/A/PetDomain: 464581ee16260f24114ce253b1f4b4f807136256ce62f590ab26f8431936c33c`
