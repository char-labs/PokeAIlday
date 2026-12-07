@AGENTS.md

## Claude Code entry point

- `AGENTS.md` is the shared repository policy. Keep common rules there; do not duplicate them here.
- Before editing a package, read its nested `AGENTS.md` if present. `apps/web/CLAUDE.md`, `apps/windows/CLAUDE.md` and `services/api/CLAUDE.md` import their package-specific instructions.
- Use the topic routes in `docs/README.md` to find the current contract, then code/tests and applicable ongoing spec/plan. Archived records are read on demand for missing intent or evidence. Product intent and implementation evidence are separate.
- Use relevant skills available in this Claude session. Run `make claude-setup` to expose locally installed shared skills in this checkout; see `docs/operations/agent-development-harness.md` for discovery, agents, and verification.
- If a requested shared skill is absent from the session list, check `.claude/skills/<name>/SKILL.md` and read it explicitly when present; availability summaries can omit entries. Do not substitute a different workflow just because the name is missing.
- Inspect available agents with `/agents`; use existing agents only within the delegation boundaries in `AGENTS.md`. Give each worker the applicable repository instructions, file ownership, acceptance criteria, and required checks.
- Codex-only plugins, tools, and running agents are not Claude capabilities. Do not claim access merely because their instructions exist on disk. If a skill needs unavailable tools, report the limit and use an available equivalent.
