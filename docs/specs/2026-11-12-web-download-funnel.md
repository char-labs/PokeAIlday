# Web download funnel

Status: Verified

The 2026-11-12 request authorizes website visit and download-click measurement. The [web product contract](../../apps/web/PRODUCT.md) defines the events and reporting.

- Measure landing page visits and direct DMG link clicks on both locales. A random ID stored for the browser tab session links the two events. Send locale and click placement with IP geolocation disabled.
- Keep native download links usable when tracking is unavailable. Count public GitHub release asset downloads independently.
- Verify the production static export, browser event delivery and the saved Mixpanel funnel.

The production build was deployed to Vercel. Mixpanel received both events from a Korean-page browser check, and the saved funnel showed a conversion. Both locale pages served their GitHub DMG links. The public asset count was checked through the GitHub API.

## QA 세션 제외

운영 사이트에 `?qa=1`로 진입하면 같은 탭의 방문과 클릭에 `traffic_type=qa`를 붙이고 일반 방문과 다른 세션 ID를 사용한다. 일반 방문은 `traffic_type=production`을 보낸다. 운영 퍼널에서는 QA를 제외하고, 공개 사이트에서 테스트 방문과 클릭이 수신되면서 퍼널에는 포함되지 않는지 확인한다.
