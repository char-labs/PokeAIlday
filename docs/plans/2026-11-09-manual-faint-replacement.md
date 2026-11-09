# Manual faint replacement

1. Update regression expectations from automatic deployment to pending choice; prove current behavior fails.
2. Remove automatic in-battle switch dispatches and make pending-faint resume idempotent. Reuse existing picker and command path.
3. Validate domain/runtime edge cases, native picker state and app build. Update current docs and record exact evidence. Preserve current unrelated test outputs/processes.

Completed with [test, native and installation evidence](../qa/2026-11-09-manual-faint-replacement.md).
