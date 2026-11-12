> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Wild entrance before Fight

Status: Verified (2026-11-09)

Approval: user clarified the remaining problem occurs on the first red button after entering the battle screen.

Previous correction moved entry abilities to `startBattle`, but the local wild scene still showed an already-entered Pokemon and required a separate red `배틀 시작` button before committing the battle/entry abilities. This did not match the user's expected visible sequence.

- Entering the visible local wild battle surface automatically plays entrance, starts that pending encounter once, then shows entry ability dialogue before Fight or move selection is available. Remove the manual start gate for healthy local encounters; retain non-local start behavior.
- No attack, PP spend, opponent action or XP is caused by entering the screen. Reopening an active battle/Fight does not replay Intimidate.
- Opening party/menu alone does not start a pending encounter. Closing/interruption during entrance leaves the encounter pending; reopening the battle surface must complete entry rather than strand it behind a removed button. Reduced Motion follows the same sequence with minimal animation.
- Do not auto-start beneath connection/update/learning/notification decision overlays or while hidden. Failed save preserves pending state and uses existing retry/error handling; no repeated automatic retry loop.
- Keep gym entry, domain entry markers, rewards, saves and audio policy unchanged.

Checks: existing entry command/runtime regressions, battle timeline tests and isolated native opening-without-start-click -> ability -> Fight -> move grid; interrupted/reopened and ability-free entry. Canonical impact: `docs/domain/local-single-player.md`. Extends [entry timing spec](2026-11-09-entry-ability-timing.md).

Evidence: [QA report](../../qa/2026-11-09-wild-entry-before-fight.md): opening without a start click, ability-first command gating, repeated Fight, interruption/reopen and ability-free prompt verified with isolated native profiles. Existing overlay and save guards reviewed.
