# Entry ability timing verification — 2026-11-09

## Reproduction and correction

Before correction, both new regression cases failed: gym start had no Intimidate receipt/stage drop, and forced replacement delayed its ability until the next strike (6 failed assertions). The command now resolves entry abilities at start or after entry hazards/send-out. `startsBattle` on the first initial ability receipt lets presentation finish the entrance before showing it. The existing persisted `ability-entered` markers suppress subsequent action/reload duplicates.

Old saves missing markers reconcile on load/save retry, save once before publishing dialogue, and spend no action. Dead entrants do not resolve abilities at this new boundary. Existing combat fallback remains compatible.

## Automated evidence

- `/tmp/intimidate-red.log`: original 2 cases failed as expected.
- `/tmp/intimidate-final-domain.log`: 296 tests / 56 suites passed, including 6 entry-timing regressions (gym start + reload, forced replacement, wild opposing Intimidate, re-entry, old unmarked save, next gym opponent).
- `/tmp/intimidate-final-runtime.log`: 25 tests / 11 suites passed; runtime receipt blocks move commands, persists the drop, and does not repeat after reopening. Old unmarked save reconciliation covered.
- `/tmp/intimidate-final-presentation.log`: 20 tests / 3 focused suites passed (dialogue projection, battle timeline, switch timeline).
- `/tmp/intimidate-build.log`: Release build succeeded; native QA used this production payload. Final rebuild/install evidence: `/tmp/intimidate-final-build.log`.
- `git diff --check` passed. These are targeted checks, not a claim of running the entire macOS test suite.

## Native QA

Used `orca computer` and a separately signed `com.pokeailday.macos.entrytimingqa` bundle/profile. Real game save was read only to construct an isolated Gyarados/Caterpie fixture; no battle action was performed on the real profile.

Artifacts: `build/ux-review/entry-timing/` (ignored).

1. `native-start-intimidate.png`: click wild battle start -> ability dialogue before any move selection. Saved state showed both PP40, opposing attack -1, both entry markers set.
2. `native-after-first-move.png`: after acknowledging entry and selecting Splash, first receipt is Gyarados's move, followed by its no-effect receipt; no delayed Intimidate. Automated tests additionally prove no duplicate in the entire action receipt list.
3. `native-gym-entrance.png`: Brock intro plays with controls disabled.
4. `native-gym-intimidate.png`: ability appears after intro, before move selection.
5. `native-gym-ready.png`: Enter acknowledgement opens action menu.

No claim of frame-exact HGSS parity or verified Korean ROM wording. Original send-out ability state reference is linked in the spec. Unrelated in-progress renderer/source-probe edits were preserved.

## Installed deliverable

Final Release rebuild succeeded. Installed and launched `/Users/yunbeom/Applications/PokeAIlday.app`; deep/strict code-signature verification passed. Executable and PetDomain hashes matched the build product:

- Executable: `35e225c2ad8f96a98f788729266325433b47a89e996416c3994f6e0290495aef`
- PetDomain: `be8035e772a502f0e2dcf8975cc34eb58882b0b70fe77aeb488539b50bf3d4f1`

Previous installed bundle retained under ignored `build/ability-qa/Before entry timing install … .app`. QA process stopped before launching the installed app. No commit/push performed for this request.
