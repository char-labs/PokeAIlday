# Web-to-macOS onboarding funnel

Status: Implemented and verified for the linked QA flow.

## First launch

The landing page keeps its direct DMG download link. After copying the app to Applications, the visitor returns to the download tab and uses an **Open PokeAIlday** link for the first launch. The link sends the tab's existing random Mixpanel session UUID to the app. The app may adopt it as the analytics ID of a newly initialized save before it records `app_first_ui_opened`. Existing saves keep their analytics IDs. A normal Finder launch continues to work with the locally generated ID.

This links the browser session to the new local profile for product analytics. The handoff carries no account ID, CLI logs, or save contents. Accept only the dedicated app URL route and a valid UUID. The public link cannot enable the app's QA mode. Test linking in an [isolated app QA profile](2026-11-12-macos-analytics-qa.md) with the matching QA web session.

## Reporting and acceptance

- In Mixpanel, use the ordered steps `web_page_viewed`, `download_clicked`, `app_first_ui_opened`, `starter_selected`, and `battle_started`.
- Use the existing operational report defaults of a 30-day date range and a seven-day conversion window. Include only `traffic_type=production` on all steps and show conversion from the previous step.
- Verify the five events share the same ID for a fresh linked QA flow. Confirm the QA flow converts in a comparison query and is excluded from the saved operational report.
- Verify that a direct Finder launch and an existing save continue to work. Historical web and app events keep their original identities. Visits that do not use the handoff can still count in the web steps.
- Update the [web product contract](../../apps/web/PRODUCT.md) and the [macOS privacy notice](../operations/macos-privacy.md) when implementing.

## Verification

The production website and notarized v0.1.0 DMG were published. Both site languages passed the browser handoff check. The DMG downloaded through the public Korean page matched the notarized file byte for byte. The browser emitted both web events and requested the app URL with the same QA ID. Launch Services opened the downloaded app with that URL and an isolated QA home. The operator selected Bulbasaur and challenged Brock. Mixpanel showed all five events under the shared QA ID, with one user at every step in the QA comparison and no data for that ID under the production filter. The [saved report](https://mixpanel.com/project/4082636/view/4579359/app/boards#id=11646842&editor-card-id=%22report-94011188%22) retained its 30-day range and production filter. A second launch against an existing local save rejected a new web ID and emitted no first-screen event.
