> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Forced battle actions from Fight

Status: Verified (2026-11-09)

Approval: user requested extending the rampage Fight behavior to the other identified categories.

- A valid local continuing Rollout/Uproar lock or two-turn charging slot bypasses the move grid when Fight is clicked or selected with Enter, as existing Thrash/Outrage/Petal Dance already do.
- A recharge turn bypasses the grid and performs only its existing rest message and opponent action. It must not select a move, spend PP or show a player attack animation.
- Retain existing duration, charge/weather exceptions, power changes, confusion, interruption and battle rules. Reuse persisted battle conditions; do not grant a free action or consume continuation PP. PP0 cannot reject an already committed continuation.
- Validate slot/move identity; missing/expired/stale state, fainted actors or forced replacement cannot trigger an automatic continuation. Ended/interrupted actions return to normal selection. Encore/choice items are not part of this change.
- Click and keyboard share one handler. Preserve local-only scope, atomic save and existing XP/exit playback.

Plan: shared domain forced-action result -> command/UI routing -> targeted domain/presentation checks -> Release/native QA. Canonical impact: `docs/domain/local-single-player.md`. Supersedes the rampage-only restriction in [previous spec](2026-11-09-rampage-fight-action.md).

Evidence: [QA report](../../qa/2026-11-09-forced-battle-actions.md). All acceptance criteria covered by domain/presentation checks and isolated native cases;330targeted tests passed.
