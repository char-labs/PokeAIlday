# Recoil / drain feedback verification

Source: pinned pret/pokeheartgold e1d5a4606640e31c44d36714ad0b5cdd9c8763fd, sub0063/0147/0246/0043/0061/0024 and effect0045. Ordinary recoil279 follows HP update; Struggle has no Rock Head/Magic Guard guard. Crash268 uses hypothetical damage/2 capped at defender maxHP/2; Magic Guard only. Drain82, Liquid Ooze720, Heal Block1054. Korean text is semantic localization, not certified Korean-release transcription.

Scope covers current natural-learning recoil moves36/38/66/394/452 (quarter/third actual damage, minimum1). The existing half-recoil branch is retained but no current catalog move exercises it. This repair does not certify every generation-specific crash edge case or add unavailable held-item/non-Kanto ability mechanics.

Domain260 tests passed (7 new grouped regressions): all five catalog moves, separate impact/user-HP pages, both acting sides, immunity, substitute/target faint, self faint skipping foe action, Struggle exceptions, drain/Liquid Ooze/Heal Block, protection/crash and Reckless's Jump Kick boost. Runtime19 passed, including queue order, duplicate action blocking, PP once and persisted HP after dialogue. Logs: /tmp/recoil-domain-complete.log and /tmp/recoil-runtime-final.log. Release build succeeded: /tmp/recoil-release.log. Existing HP-only playback is reused; no presentation source changed, so the expensive934-move renderer was not repeated for this domain-only repair.

Isolated native bundle com.pokeailday.macos.recoilqa; separate save, production save never replaced. Evidence: build/ux-review/recoil/.
- Take Down: opponent220→194, user100→94, PP20→19, opponent Splash40→39. Impact screenshot retains user100/100; recoil result screenshot shows94/100 with named reason. native-take-down-impact-before-recoil.png, native-take-down-recoil-complete.png, native-take-down-opponent.png and native-take-down-result.json.
- Double-Edge: opponent220→186 (damage34), user100→89 (recoil11), PP15→14 and foe Splash40→39. Impact keeps user100/100 until the separate recoil page. native-double-edge-impact-before-recoil.png, native-double-edge-recoil-complete.png and native-double-edge-result.json.

Earlier failures were test-fixture issues: preexisting Protect conditions are cleared when a round starts, so the protection regression now uses the foe's actual Protect move; normal/Reckless damage initially both fainted the weak target, so comparison now uses a healthy high-HP target. Neither failed attempt is reported as a passing run.

Impeccable updated to4.8.1 in the existing /Users/yunbeom/.codex/skills/impeccable user path. The updater did not recognize that legacy path; a temporary external installation supplied the compiled update, and the previous user skill was backed up to /tmp/poke-impeccable-before-4.8.1. No project skill installation was created.

Final installed Release app/domain hashes match the built product, deep signature verification passed, and the canonical app was relaunched. Existing saves were retained. Whitespace and changed-document links checked at handoff.
