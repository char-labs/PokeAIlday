> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [apps/web/PRODUCT.md](../../../apps/web/PRODUCT.md), [apps/web/DESIGN.md](../../../apps/web/DESIGN.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Website Korean and English localization

> Status: Verified
> Last verified against code: 2026-11-10
> Owner: product owner
> Related plan: ../plans/2026-11-10-web-localization.md

## Intent and approved scope

The user requested Korean as the website default and a Korean/English selector beside the upper-right download button. Preserve the current pixel design and product claims. Translate the entire landing page, interactive preview, download menu, accessibility labels, and metadata. Native macOS localization and release publication are outside this change.

## Acceptance criteria

- `/` renders Korean by default; `/en/` renders English. Reloading retains the URL language without browser-language detection or a language flash.
- Both pages expose a keyboard-accessible `Language` disclosure to the left of the rightmost Download button. It opens Korean and English links below, identifies the current language, and closes with Escape, outside click, or focus departure.
- Each page renders the matching document language and description. Language alternate links connect both versions.
- Preview selection, FAQ disclosures, download dismissal, and section links work in both languages.
- Korean and English fit desktop and narrow mobile widths without horizontal overflow; controls remain usable by keyboard and touch.
- Static export remains supported. Public downloads remain marked as preparation in both languages.

## Evidence and decisions

- Existing source: `apps/web/src/app/`; design and product truth: `apps/web/DESIGN.md`, `apps/web/PRODUCT.md`.
- Approved intent: user request in this session. The user subsequently requested a Language button with a dropdown and Download at the far right.
- Use two static routes and root layouts to render the correct HTML language. No translation service, new dependency, account preference, or browser redirect is required.

## Documentation impact and verification

Update website PRODUCT and DESIGN language behavior. Verify with `make web-build`, real-browser desktop/mobile interaction checks, Impeccable detector, and `git diff --check`. Store browser evidence in ignored `output/playwright/`.

## Verification evidence — 2026-11-10

- `make web-build`: passed, including TypeScript and static `/` and `/en/` export.
- Served the actual export locally and exercised both languages with Playwright at 320, 375, 390, 520, 768, 900, and 1440px. Verified no horizontal overflow, correct mobile table widths, download menu viewport bounds, Escape focus restoration, and 44px language targets.
- Both languages: six preview selections, four FAQ disclosures, download outside-click dismissal, release-section navigation, reload persistence, document language/description, language alternatives, and keyboard language navigation passed. English visible copy contains no Korean except the Korean language link.
- Reviewed the rendered desktop/mobile pages and mobile menu/support table screenshots. Fixed an inherited mobile last-cell width that made translated support text too narrow.
- Impeccable detector: empty findings (`[]`). `git diff --check`: passed. React review: shared server markup, type-only client imports, localized string props, and existing state/event behavior preserved; no runtime localization dependency added.
- Evidence (ignored local artifacts): `output/playwright/web-i18n-smoke.txt`, `web-i18n-design-check.json`, `web-i18n-{ko,en}-{desktop,mobile,mobile-menu,mobile-support}.png` in the same directory. Smoke driver: `output/playwright/web-i18n-smoke.js`.
- Scope limitations: viewport emulation, not physical phones. No publication, deployment, or native app changes. An existing automatic favicon request returned 404 on the initial baseline; no favicon change is included.

## Follow-up: language dropdown and rightmost Download

The user replaced the segmented selector with a `Language` button opening `한국어` and `English` below, and requested Download on the far right. Implemented a native-button disclosure with language links, current-language highlighting, outside-click/focus-departure dismissal and Escape focus restoration. The existing route and translation behavior is unchanged.

Verification: `make web-build` and `git diff --check` passed. Playwright exercised both languages at 320, 375, 520, 768, 900 and 1440px: rightmost Download, both dropdown viewport bounds, language selection, Tab order, Escape/focus restoration, outside-click and focus-departure closure, English reload persistence. Reviewed desktop and mobile screenshots. Detector returned `[]`.

Current dropdown evidence supersedes the earlier segmented-control interaction evidence: `output/playwright/web-language-dropdown-smoke.{js,txt}`, `web-language-dropdown-{ko,en}-{1440,375}.png`, and `web-language-dropdown-design-check.json` in the same directory.

### Localized language button label

The button reads `언어` on Korean pages and `Language` on English pages, using the same localized catalogue label for the group and visible button. The button language matches the page locale; the language links retain their own language attributes.

Verification for the localized label: static build/typecheck passed; browser assertions checked both button labels, matching language attributes, and opening the dropdown in both locales. Reviewed header captures `output/playwright/web-language-label-{ko,en}.png`. Detector returned `[]`.
