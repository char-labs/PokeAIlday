# Change specs and current contracts

## Reading order and authority

Use the topic routes in [docs/README](../README.md), then the affected code/tests. Current domain, architecture, guide and ADR pages hold approved intent and constraints. Read an active change spec or plan only when it applies to ongoing work. Search file names/topics before returning large content searches; do not preload a directory.

Code/tests show observed behavior, not approval. ADRs record durable rationale. When these disagree, identify both sources and resolve the decision; do not silently rewrite intent to match code. A historical verification date does not prove current behavior.

## Choose the smallest useful procedure

| Work                                                                               | Required record                                                                                                |
| ---------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------- |
| Question, investigation, typo, dependency-only maintenance                         | Evidence/checks in the handoff; no new feature spec                                                            |
| Restore already-approved behavior or make a small implementation-only fix          | Existing contract and targeted regression evidence; update the current contract only if its statement is wrong |
| New user-visible behavior, domain rule, privacy, compatibility or migration choice | A short approved change spec before implementation                                                             |
| Multi-step implementation                                                          | A focused active checklist; no separate plan for a trivial change                                              |

A change spec records the delta, acceptance criteria, constraints, unresolved choices and current-contract impact. Reuse [the template](../spec-template.md); do not copy the project's general rules or a completed feature's entire history. An explicit user approval/request can approve the stated scope; do not ask again for the same decision. Material new decisions still require resolution before their dependent implementation.

## Implement and verify

1. Establish the current contract and observed code/test behavior. Read a historical source only for a missing requirement, approval provenance, regression or execution evidence.
2. Implement the approved change in reviewable slices. Update the spec if its scope changes; resolve material changes before continuing that slice.
3. Update affected current contracts and accurate README/user claims in the same change. Add an ADR only for a durable technical decision.
4. Verify the acceptance criteria with targeted tests/manual evidence, review the diff and documentation links, and report skipped checks or limitations. Mark Verified only for the scope actually supported by evidence.

## Completion and history

`docs/specs/` and `docs/plans/` are the working area, not an ever-growing prerequisite reading list. Their indexes distinguish approved work, incomplete verification and records awaiting lifecycle review. Draft, reviewing, partial or unclear work must not be promoted or archived merely because of its date or a checked box.

After a contained change is complete:

- Record where its valid intent, constraints, unresolved matters, compatibility rules and verification limits are retained in current contracts/tests/ADRs/QA.
- Move the completed change spec/plan to `docs/archive/specs/` or `docs/archive/plans/`, preserving its original text and evidence. Fix inbound and moved-document relative links and keep a receipt linking old/new locations to the current-contract route.
- History is not a second current contract to update on every later change. Later behavior changes update current contracts and the active change spec. Add an explicit supersession pointer when needed; do not rewrite old checks as if rerun today.
- Archival does not itself invalidate accepted requirements. If a current contract lacks a relevant detail, retrieve the preserved source before implementing and reconcile the current contract. Partial replacements may remain in the working index until their still-valid portions are accounted for.

Use [archive navigation](../archive/README.md) on demand. Do not automatically load the archive or treat every archived statement as obsolete. Dated historical sources retain original formatting (the Prettier ignore is scoped to those records); archive indexes/current contracts are formatted and Markdown file links remain checked. No source deletion, automatic intent derivation, automatic approval, Wiki generation or new search service is part of this workflow.

## Evaluation and adoption

The user approved this lifecycle change on 2026-11-12 after the [spec/context comparison](../qa/2026-11-12-spec-usefulness-and-cleanup.md). That evidence supports selective reading and history separation in the measured cases; it does not establish an overall development-cost saving. The original spec-first pilot's approval/privacy boundaries remain. Skills are optional; durable artifacts stay under neutral repository paths.
