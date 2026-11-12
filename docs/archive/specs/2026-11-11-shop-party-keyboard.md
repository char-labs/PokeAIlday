> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/guides/macos-controls.md](../../guides/macos-controls.md), [docs/design/hgss-interface.md](../../design/hgss-interface.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Shop paging and party return navigation

> Status: Verified
> Last verified against code: 2026-11-11
> Owner: product owner

The user requested left/right paging in the Friendly Shop and directional access to the party screen's Return button.

- Shop left/right changes the current page, clamped at the first and last page. Up/down and numbers select products. Existing brackets/Page Up/Page Down and mouse page controls remain available. Open item confirmations keep ownership of directional input.
- Party arrows include Return in the visible selection cycle. Left/right traverse occupied slots and Return, while up/down retain two-column navigation and reach Return at a column boundary. From Return, up/left selects the last occupied slot and down/right selects the first. Numbers select occupied Pokémon slots. Enter on Return opens the main menu, matching its mouse action.
- Exactly one target is highlighted. Empty party slots cannot receive selection. Mouse-opened details and navigation to another screen reset Return focus.

Verification will cover parties of 1–6, empty/partial lists, page boundaries, confirmation isolation, targeted presentation tests and macOS build. Update the current controls guide and keyboard spec. Computer Use remains stopped per the user's earlier request.

## Verification evidence

- Targeted PetPresentation tests passed, 13 tests across GameKeyboardTests, ItemActionNavigationTests and ShopKeyboardTests. Party navigation covers 1–6 members, partial rows, empty lists and invalid numbers. The shop test mounts the production item browser in a hidden NSWindow and sends physical key events through GameKeyboardRouter, verifying paging boundaries, preserving selection at a blocked page boundary, sequential product selection and confirmation ownership.
- Release application build passed. Installed the resulting app and verified that its executable matches the built executable before launching it.
- Reviewed the party Return selection wiring and highlighting. Full live party-screen interaction has not been automated. Computer Use stayed stopped.
- Build/test logs are under `/tmp/pokeailday-navigation-{tests-confirm,build-confirm}.log`. `git diff --check` passed.

## Pet-click entry follow-up

The user requested that clicking the desktop pet open the main menu instead of restoring the last party screen. On a manual closed-to-open transition, show the main menu and reset party-summary, recovery-item and party-return focus state. Clicking the pet while the panel is open still closes it. Notification and automatic onboarding entry points retain their dedicated destinations.

Pet-click follow-up verification: Release build passed and the built executable was matched to the installed app before relaunch. Reviewed both tap and accessibility activation calling the same entry handler. Live mouse interaction was not performed. Build log: `/tmp/pokeailday-menu-entry-build.log`.
