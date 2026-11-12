> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Recoil and HP-effect feedback

Status: Verified 2026-11-08 for the scoped current catalog and documented evidence limits; approved by the user's request.

Observed: damage-based recoil and Struggle reduce HP without a result page. Attack receipts already contain final user HP, so impact and recoil scroll simultaneously. Draining and Liquid Ooze also lack explanation. Keep earlier uncommitted work intact.

Scope: all current catalog recoil (quarter/third actual inflicted damage, minimum1; existing half branch retained but no current natural-learnset move selects it), Struggle (quarter max HP, bypass Rock Head/Magic Guard), Jump Kick/High Jump Kick crash (Gen4 hypothetical half damage capped by half target max HP, Magic Guard only), draining restoration and Liquid Ooze inversion. Emit named result pages only for applicable effects; split user HP scrolling from attack impact. Preserve recoil after target faint/substitute, stop foe action when recoil faints user, and retain deterministic PP/RNG/save boundaries. Audit Reckless's Jump Kick boost, which is currently missing. Heal Block prevents drain healing with an explanatory page; Liquid Ooze precedence follows source. Existing unavailable held-item mechanics and non-Kanto abilities are outside this focused repair.

Original evidence: pinned pret/pokeheartgold e1d5a4606640e31c44d36714ad0b5cdd9c8763fd sub0063/0147/0246/0043/0061/0024, msg0197 IDs279/268/82/720/1054. Korean is semantic localization, not verified Korean-ROM transcription. No audio or new visual world.

Acceptance: each current recoil move's fraction and immunity; actual inflicted damage/substitute cap; explicit attack then HP-effect page, correct player/opponent role; Struggle exceptions; miss/protect/type immunity and crash; drain/inversion/block; KO ordering; runtime duplicate/save guard. Run Domain/runtime/presentation regressions, Release build and isolated native recoil flow; update current knowledge.


Verification: [checklist](../plans/2026-11-08-recoil-feedback.md), [automated/native evidence](../../qa/2026-11-08-recoil-feedback.md). Current knowledge updated in docs/domain/local-single-player.md.
