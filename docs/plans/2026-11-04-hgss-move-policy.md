# HGSS move-policy implementation

Spec: [HGSS move policy](../specs/2026-11-04-hgss-move-policy.md). Current domain rules: [기술·타입·능력치](../domain/hgss-moves.md).

1. Import pinned HGSS learnsets, historical move values, pre-Fairy types and Gen IV matchups into a new immutable ruleset.
2. Separate the public combat contract, pure domain calculation, application facade, learning orchestration and jOOQ catalog adapter according to the concurrent architecture refactor.
3. Persist four-slot learning choices/checkpoints, reject client move/queue forgery, and pin battle rules across turns.
4. Replace simplified strikes with priority/speed, physical/special stats, type multipliers and stage/status effects; emit authoritative presentation events.
5. Preserve all new metadata in macOS save codecs; add learning choices and type/stage feedback without client-side damage policy.
6. Run Kotlin style/architecture/API checks, contract lint, macOS codec/timeline/visual tests and app build. Keep full-cartridge simulation limitations explicit.

## Implementation and verification

Implemented against the concurrent API-layer refactor: HTTP adapters and request/response types are separated; `HgssCombatEngine` exposes the module contract, `HgssCombatRules` holds pure rules, and the application facade delegates to it. Catalog SQL remains in the jOOQ persistence adapter.

Verified: 45 API tests, 49 macOS package tests, `make api-lint`, `make contract-lint`, `make layout-check`, and the production macOS Xcode build passed. The production app was not launched. Offscreen component rendering produced battle/learning snapshots and a battle GIF under ignored `docs/generated/hgss-audit/`.

The published catalog covers 151 species and 371 moves: 225 executable definitions and 146 explicitly unsupported definitions. Unsupported behavior is not substituted with ordinary damage. See the domain document for limitations.
