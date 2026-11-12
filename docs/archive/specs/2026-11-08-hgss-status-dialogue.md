> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# HGSS status result dialogue repair

Status: Verified 2026-11-08 against scoped source, automated checks and isolated native battles. Approved by the user's request.

Observed: LocalCombat silently skips existing/non-applicable major statuses and does not emit successful infliction pages. Keep uncommitted revival-item work intact.

Use pinned HGSS subscript/message IDs to distinguish already affected, incompatible major status, type immunity, ability protection, Safeguard, substitute and successful infliction. Global accuracy/protection gates retain original precedence; direct non-damaging status failures announce a reason without the successful move animation. Damaging moves keep their damage and silently skip inapplicable secondary status effects. Successful primary/secondary infliction produces a separate named result page. Preserve PP cost, one opponent action, residual damage and next command prompt. Status badges must appear at the outcome page, not prematurely on the move announcement.

Audit sleep, paralysis, burn and confusion alongside poison/toxic; distinguish poison/burn residual wording. The public pinned text bank is en_US only: Korean strings are reviewed semantic translations, not verified verbatim Korean-release text. Record that limit rather than claim complete Korean original parity. Verify exact Korean release wording when an authoritative Korean capture is available.

Source: pret/pokeheartgold e1d5a4606640e31c44d36714ad0b5cdd9c8763fd, status subscripts and files/msgdata/msg/msg_0197.json. Do not claim every467-move original-game behavior has been exhaustively verified by this focused repair.


## Source evidence

Pinned source: https://github.com/pret/pokeheartgold/tree/e1d5a4606640e31c44d36714ad0b5cdd9c8763fd

- sub0022/sub0047: poison/bad poison share already-poisoned message76; success63/79.
- sub0018/sub0025/sub0031/sub0037: sleep/burn/paralysis/confusion success47/85/120/156 and repeat57/98/133/159.
- msg0197: generic failure796, no effect27, Safeguard200. Public bank language is en_US.
- battle_controller_player.c ov12_0224B498: zero-power type-chart exemption, Thunder Wave exception. Levitate/Magnet Rise type immunity belongs to this gated calculation; Sand Attack can lower a levitating target's accuracy.
- ov12_022503EC: direct effects run only after global accuracy/protection succeeds. Soundproof has an explicit global exception before miss/protection failure handling.
- effect0105/0128: Swagger/Flatter announce stat rise before confusion, omit stat-cap text, fail only if both raised stat and confusion are already saturated.
- Damaging secondary status rejection remains silent. Critical/effectiveness pages precede successful secondary status; contact ability status and Synchronize get result snapshots.


Verification: [implementation checklist](../plans/2026-11-08-hgss-status-dialogue.md), [native evidence and checks](../../qa/2026-11-08-hgss-status-dialogue.md). Current knowledge updated in docs/domain/local-single-player.md. Korean verbatim wording and exhaustive467-move behavioral equivalence remain unverified.
