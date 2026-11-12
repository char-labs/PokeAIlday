> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Fight action during rampage

Status: Verified (2026-11-09)

Approval: user requested continuing Thrash/Outrage directly from Fight.

Local battle's existing `rampage-turns`, `locked-slot` and `locked-move` state determines continuation. While valid, clicking Fight or selecting it with Enter submits the locked slot without opening the move grid. Initial selection and post-rampage turns keep the normal move grid. This also covers Petal Dance, which already uses the same domain rampage state.

Validate the slot/move identity and living actors; do not continue on pending forced replacement or stale state. PP0 does not block continuation: the existing domain spends PP only on the first use. Preserve duration, confusion, interruption, switching and damage rules. No network/authority behavior changes.

Checks: presentation policy cases, domain Thrash/Outrage duration/PP/confusion regression, native Fight click and keyboard action. Canonical impact: `docs/domain/local-single-player.md`.

Evidence: [QA report](../../qa/2026-11-09-rampage-fight-action.md). Shared continuation validation fixes zero-PP rejection without changing PP or turn policy.

Extension: [other forced battle actions](2026-11-09-forced-battle-actions.md) expands the shared Fight policy beyond rampage to existing Rollout/Uproar, charge and recharge states.
