> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Entry ability timing

Status: Verified

Last verified against code: 2026-11-09

Approval: user requested correction of delayed Intimidate.

## Intent and acceptance

- Local wild/gym battle start resolves entry abilities before move selection, without consuming PP, HP, RNG or a turn.
- A switch/replacement resolves hazards, then surviving entrants' abilities after the send-out receipt, before any action. An ability activates once per entry and can activate again after leaving/re-entering.
- Entry dialogue blocks the command menu. Initial entrance animation completes before ability dialogue; subsequent move selection does not replay the ability.
- Existing serialized entry flags remain compatible. Old saves missing flags reconcile once on load/retry before move selection; standalone combat retains the lazy fallback.
- Preserve autosave transaction, healthy representative fallback, existing audio deferral and unrelated renderer work.

## Evidence and scope

Observed baseline before the entry-timing correction: `LocalCombat.turn` and `singleActionTurn` resolved entry abilities lazily; `startBattle`/`startGym` did not, and forced switches could defer until the next move. HGSS send-out state checks Intimidate once for a living entrant: [pinned source](https://github.com/pret/pokeheartgold/blob/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd/src/battle/overlay_12_0224E4FC.c).

No claim of exact Korean ROM wording or full ability parity. Current knowledge: `docs/domain/local-single-player.md`. Plan: [entry ability timing](../plans/2026-11-09-entry-ability-timing.md).

## Verification

All acceptance criteria passed via domain/runtime tests and native wild/gym flows. [QA evidence](../../qa/2026-11-09-entry-ability-timing.md) records 341 passing targeted tests, Release build and isolated screenshots. No architecture, save schema, audio or server changes.

Visible-flow follow-up: [wild entrance before Fight](2026-11-09-wild-entry-before-fight.md) removes the remaining manual red start gate for healthy local wild encounters. Earlier QA that clicked `배틀 시작` records the prior flow, not the updated one.
