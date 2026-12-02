<!-- Write the PR title and description in English. Keep the PR within the scope of an issue approved by the owner (status: approved). See CONTRIBUTING.md. -->

Closes #

## Changes

<!-- Start with what changes for users, then briefly describe the implementation. -->

## Deviations from approved scope

<!-- Write "None" or link to the issue comment where the revised scope was approved. -->

## Verification

<!-- Check only the tests you ran. Explain any skipped checks. -->

- [ ] `make macos-test`
- [ ] `make ui-check` (for UI changes)
- [ ] `make check` (for web, API, contract, or documentation changes)
- [ ] Verified in the running app:
- Skipped checks and reasons:

## Screenshots

<!-- For UI changes, attach before and after screenshots. Include a reference capture when applicable. For other changes, write "Not applicable". -->

## Checklist

- [ ] Updated the relevant `docs/specs/` spec and current contract documentation for any user-visible behavior or game rule changes.
- [ ] Verified that the changed UI can be operated with the arrow keys, Enter, and Esc, if applicable.
- [ ] Added no prompt or response collection, telemetry, or log uploads.
- [ ] Committed no secrets, tokens, or save keys.
