# Badge case visual cleanup verification

2026-11-09. Scope: existing badge screen layout, artwork and copy. Challenge/progression rules and commands unchanged.

## Result

- Four columns/two rows of badge icons; full-color/check for earned, outline highlight for next, muted/lock for later badges.
- Short badge labels; complete badge names, leaders and lock conditions remain in accessibility descriptions/help.
- One next-leader/city/party summary and one compact challenge action. Busy, login, encounter, missing-pet and recovery hints remain concise.
- Existing pixel frames/palette/fonts retained; footer copy shortened.
- PokeAPI badge illustrations are pinned and unmodified; they are not represented as HGSS-native sprite exports. Provenance and hashes are in `MenuUIIcons/GymBadgeIcons.json`; all eight hashes verified.

## Executed verification

- `tuist generate --no-open` succeeded.
- `xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetPresentation -destination 'platform=macOS' -only-testing:PetPresentationTests/GymBadgeCaseVisualTests -only-testing:PetPresentationTests/GymBattlePresentationTests test`: five tests passed. Log `/tmp/poke-badges-finaltests.log`.
- Visual test checks actual rendered intrinsic height at492-point width across badge tiers0/1/4/7/8, ready and busy states: all ten variants fit within294points. Checks all eight icons exist in the test bundle. After making its output location portable, the visual test was rerun and passed (`/tmp/poke-badges-portabletest.log`).
- `xcodebuild -workspace PokeAIlday.xcworkspace -scheme PokeAIlday -destination 'platform=macOS' -configuration Debug build`: BUILD SUCCEEDED. Log `/tmp/poke-badges-app.log`.
- Inspected rendered0/7/8-badge states at `build/badge-case-qa/frames/`; final portable snapshots are under the system temporary directory in `poke-badge-case-frames/`.
- Inspected an isolated native512×384-point preview using the actual badge view, menu header and prompt components. All8 badges, the next-leader party, challenge and footer fit with no overlap. AX output retained badge names, locked reasons, progress count and the target-specific challenge label.
- Impeccable detector returned an empty finding list for the changed badge view. It is not a substitute for native visual inspection.
- `git diff --check` passed. Spec/plan/QA/domain links checked.

The preview used an in-memory fixture and did not access real saves, notifications or accounts. It was stopped and its temporary app bundle unregistered/moved to Trash after inspection. The installed app was not replaced or restarted. Native live-game challenge execution and the full macOS suite were not repeated for this presentation-only refinement. No commit/push performed.

## User-requested installation and old-build cleanup

At the user's subsequent request, replaced `~/Applications/PokeAIlday.app` with the verified Debug build and relaunched it. Installed executable, debug library and badge manifest hashes match the built app; deep/strict signature verification passed. Opened the real app's badge menu and confirmed the new icon case, progress, leader/party and disabled reason for the preserved encounter state. No challenge action was invoked.

Moved27 obsolete project-build entries/old DerivedData directories plus the prior installed bundle to Trash. Preserved `build/hgss-frame-reference`, `build/hgss-original-animations` and current Xcode DerivedData. Verified all four observed comparison reference inputs, quartet-final-app and lunge-move-scripts.json remain. Cleanup receipt: `/tmp/pokeailday-build-cleanup-receipt.json`. This installation supersedes the earlier no-install statement above.
