# Spec-Driven Development Pilot

## Purpose

Trial a spec-first workflow on PokeAIlday feature changes and keep the spec and project knowledge current as behavior changes. The repository is a single polyglot monorepo, so this pilot uses the existing Markdown specs, plans, architecture docs, domain docs, ADRs, and Make/CI checks. It does not introduce an automated code-to-wiki generation system.

## Sources of truth

- **Approved product intent and constraints:** current product/domain docs and accepted feature specs.
- **Why a durable technical choice was made:** ADRs.
- **What the application currently does:** source code and tests.
- **Execution status:** implementation plan and pull request/commit history.

When these disagree, do not silently rewrite intent to match implementation. Report the discrepancy, identify the evidence, and update the intended source after the product owner resolves it. Completed plans are historical records, not current product specifications.

## Pilot procedure

### 1. Select a pilot change

Use the next contained feature request that changes user-visible behavior or a domain rule. Pure typo fixes, dependency-only maintenance, and exploratory spikes can use a lighter flow. Avoid selecting a broad migration as the first pilot.

### 2. Establish a baseline

Before editing, inspect the affected implementation, tests, current product/domain docs, relevant architecture docs and ADRs. Note the current behavior and any contradiction or unknown. Do not treat an old plan as current without checking the code.

### 3. Draft and approve the spec

Create a dated file under `docs/specs/` using `docs/spec-template.md`. State observable behavior and acceptance criteria, applicable edge/failure cases, constraints, evidence, unresolved decisions, and documentation impact. Keep facts, approved decisions, and proposals distinct. Ask the user to resolve questions that materially alter behavior, privacy, compatibility, or architecture. Mark the spec Approved before implementation.

### 4. Plan and implement against the spec

Create a matching dated plan under `docs/plans/` for multi-step work. Link it from the spec. Implement in small slices, using acceptance criteria as the checklist. If implementation reveals a spec gap or an approved behavior change, pause that slice, update the spec and plan, and get approval for material changes before continuing.

### 5. Update project knowledge with the change

In the same change set, update every current canonical doc whose stated behavior or architecture changed: product overview/policy, domain or architecture pages, API contract docs, operations/deployment guidance, and relevant indexes. Update README claims when externally visible capabilities change. If no project knowledge page changes, state why in the spec. Add an ADR only for a durable architectural decision; do not create one for routine implementation details.

### 6. Verify behavior and documentation

Run targeted checks that cover the acceptance criteria and affected packages. Review the diff against the spec and confirm:

- every acceptance criterion has code/test or manual evidence;
- no implementation behavior was introduced outside the approved scope;
- documented current behavior matches code and tests;
- internal links resolve and changed docs are included;
- user-facing claims remain accurate.

Mark the spec Verified and update its “Last verified against code” date only after this review. Record the checks and any skipped platform checks in the implementation handoff.

### 7. Keep it fresh after merge

Any later behavior change touching a Verified spec must update that spec and related knowledge pages in the same PR. When a spec is replaced, mark it Superseded and link the successor. Do not leave a current-looking spec silently stale.

## Pilot evaluation

After the first feature change, review whether the flow caught ambiguities before coding, whether required docs were easy to identify, and whether the verification step found discrepancies. Simplify fields that did not help; add automation only for repeated, deterministic checks. A human still approves product intent and policy.

## Not in the pilot

- Automatically deriving business intent from code.
- Automatically merging AI-generated spec/wiki changes.
- Building a separate wiki site, semantic index, bot, or PR automation before a real need is demonstrated.
- Requiring full design docs for questions, typo fixes, or low-risk maintenance.
