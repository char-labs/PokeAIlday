# HGSS confusion feedback implementation

Approved direction: user's 2026-11-09 request to research and copy HeartGold's original effect.

1. Trace pinned HGSS subscripts37–40, battle animation6, archive61 member6 and SPA27 emitter5. Export the unmodified common script with source hashes.
2. Emit explicit confusion receipts for infliction, action checks and recovery. Preserve combat RNG/damage and HP ordering; no string matching.
3. Reuse original script/particle/audio playback, with actor=target as in the original controller. No invented shaking or persistent decoration.
4. Run focused domain/presentation tests and isolated native visual QA; document evidence and limits and review scoped diffs.

Completed with [verification evidence and limits](../qa/2026-11-09-confusion-feedback.md).
