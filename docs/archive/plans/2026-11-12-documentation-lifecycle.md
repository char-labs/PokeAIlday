> Change history — completed 2026-11-12. Documentation lifecycle work only; no product behavior or feature-verification claim. Current contract: [change-spec procedure](../../operations/sdd-pilot.md).

# Documentation lifecycle cleanup

Status: Completed (documentation/instruction scope only) — user approved the recommendations in the spec usefulness/cleanup review on 2026-11-12. This is documentation and instruction scope work; no product behavior changes.

- [x] Route routine work through existing current contracts; retain short specs for new behavior/policy and reuse acceptance criteria for maintenance.
- [x] Move API-only rules into package AGENTS with Claude imports; preserve every rule and verify discovery.
- [x] Correct local/default versus preserved-online guide wording against approved intent and current source.
- [x] Preserve completed spec/plan bodies, verification limits and all reference targets when separating history; leave Draft/unclear/partial work discoverable.
- [x] Record per-file current-contract/evidence routes, check links and benchmark fixtures without paid model reruns, review the diff and measure the resulting active context surface.

Acceptance: no discarded source content, no broken migration links, no lost API policy, no approval/state promotion, no staging/commit/push. The migration receipt records old and new locations and hashes; archival means recorded change history, not that every accepted requirement is obsolete. Any requirement missing from a current contract remains recoverable from the archived source before implementation.

Verification: layout/Markdown path checks, benchmark self-tests, original Git source/body hashes, preserved API-rule comparison and no-tools package-instruction discovery in both CLIs. No application/API feature tests or live UI checks were rerun. Archived source formatting is preserved; current contracts/indexes use Prettier.
