> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/local-single-player.md](../../domain/local-single-player.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Main menu activity notices

> Status: Verified
> Last verified against code: 2026-11-10
> Owner: Product owner

The user requests a visible distinction between wild battle encounters and pending move learning in the existing main menu.

- Keep the menu canvas and six destinations. Add compact text badges to Battle (new encounter, battle in progress, or battle learning) and Pokémon (pending move count and evolution).
- Derive badges directly from current state. No unread flag or dismiss-on-view behavior. Processing the encounter/learning/evolution removes the corresponding badge.
- Learning already reserved in the battle receipt queue belongs to Battle, not the Pokémon badge. Other pending learning remains visible independently.
- The menu footer briefly lists pending activities; an idle menu keeps its existing prompt. Badge text and accessibility labels communicate meaning without relying on color.
- Do not let the automatic outside-battle learning overlay cover the main menu. Selecting Pokémon reopens deferred pending learning; a battle checkpoint remains on the battle route.
- No OS notification, encounter, save schema, reward or battle rule changes.

Verify state combinations, cleared states, queued battle learning and the native menu dimensions. Update [local game UI](../../domain/local-single-player.md).

## Evidence

`MainMenuAttentionTests` and `BattleMoveLearningFlowTests`: 6 tests passed. State checks cover independent encounter/learning, actual resolution, battle learning ownership and evolution. The 240-point menu-row fixture renders both Pokémon badges together without clipping (`/tmp/pokeailday-menu-attention.png`), inspected visually. Existing menu dimensions and arrangement remain unchanged. App build and installed-test-app update are recorded in the handoff.

Installed Debug app updated, deep signature/executable hash verified, then native menu opened. The real pending encounter displayed `배틀: 새 출현` and footer `야생 출현` without entering or resolving the battle. No test encounter or learner was injected into the real save.
