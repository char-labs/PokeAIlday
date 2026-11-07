# Party icons and move-learning confirmation repair

Status: Approved by the user's bug-fix request.

The battle switch picker incorrectly receives desktop pet artwork instead of the menu icons used by the regular party. Use the same icon provider while preserving party bounce, HP/status, selection and disabled states.

The real profile has an active wild battle and pending moves. Summary incorrectly offers move learning although `TrainerGame.chooseLocalMove` rejects decisions during battle. The answer flow also unconditionally resets to No, hiding the failed intent. Preserve the existing domain policy: pending learning remains deferred until the battle and its presentation receipts finish. Suppress the learning overlay in both summary and global entry points during that period. Do not modify or discard pending moves or end the user's battle.

A submitted Yes must stay selected until committed changes advance the screen. A new question defaults to No. Mouse and keyboard follow the same flow; busy commands consume input without repeating the mutation. Cancellation preserves pending moves, explicit give-up remains a separate confirmation, and changing pending move or Pokémon resets the question state.

Verify targeted flow/callback tests, battle/menu icon rendering, blocked-learning cases, actual isolated native UI with persisted results, Release build and screenshots. Preserve the real save; no commit/push is requested.

Verified 2026-11-08:26 targeted Presentation tests and14 app-runtime tests passed; cleanly reproduced Yes resetting with3 failing assertions before repair. Release and ad-hoc signature checks passed. Actual isolated native UI verified battle icons, active-battle summary suppression with pending moves retained, keyboard Yes replacing Vine Whip with Razor Leaf, four committed-result pages, next pending offer, mouse No/give-up cancellation and Escape preserving pending Sweet Scent. Evidence: `build/ux-review/party-learning-confirmation/`; test/build logs and screenshots saved there. Canonical app relaunched on real summary; real battle, moves and pending choices were not resolved by QA. Before push, the complete macOS suite was rerun: all7 schemes and680 registered tests passed, with the optional deferred-WAV audit skipped. This includes934 actual scene role receipts for all467 moves. The separated intermediate runtime snapshot also built successfully.
