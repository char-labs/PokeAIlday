# All-move playback completion

Status: Approved by the user's request to finish remaining move playback, Korean grammar and battle XP.

Preserve HGSS source assets and authored timelines for all467 move scripts. Validate both actor directions using the actual scene renderer; fix source-proven missing visibility, palette and transition behavior. Schedule original sound sequence events from the same script clock; do not substitute generic effects. Preserve combat RNG and transactional save boundaries.

Keep existing token progression and the approved per-opponent alive-participant battle XP policy. Audit all151 names and legacy user-facing dialogue paths for Korean postpositions. Experience pages must not resurrect a fainted opponent; bridge the existing faint feedback into local receipts.

Verification: all-move renderer manifest, targeted source regressions, domain grammar/XP checks, complete macOS suite, Release build and isolated native app checks. Original-frame comparison is a separate evidentiary requirement: rendered coverage cannot establish it. Do not mark all original video comparisons complete without reference captures.

Boundary: animation467 coverage is separate from local combat mechanic eligibility. Record unsupported battle mechanics explicitly rather than setting unsupported flags to true.

## Follow-through on actual mechanic gaps

The audit found89 actual unimplemented local battle rules after Teleport was implemented, distinct from animation playback. The user's instruction to finish all incomplete work includes these rules. Implement source-defined single-battle behavior in three disjoint groups:31 damage,27 support,31 control. Preserve original failed-move behavior in inapplicable single-battle contexts; do not replace missing rules with generic damage or enable unsupported flags without code/tests. Temporary forms, copied moves/types/abilities and side conditions must survive saves during battle and clear according to switch/end rules, without overwriting permanent profile progression.

## Audio deferred — 2026-11-08 user decision

Audio playback is outside the current release scope. Do not bundle WAV/SDAT files in the app or DMG. Preserve the exporter and dormant playback code for future work; generated clips live only in ignored `build/hgss-deferred-audio`. The shipping `HGSSMoveTiming.json` retains script wait lengths without audio playback. This decision supersedes earlier audio completion checklist items.
