# 관장 배지 획득 분석

상태: 구현 완료, 운영 수집 확인 남음
승인: 2026-12-09 사용자 요청. 8번째 관장 클리어 수를 물었는데, `boss_cleared`로는 그린을 이긴 사용자만 셀 수 있었다. 사용자가 "해당 이벤트도 추가해줘"라고 요청했다.
현재 계약: [제품 가치 측정](2026-11-09-product-value-metrics.md), [macOS 개인정보 안내](../operations/macos-privacy.md)

## 변경과 수용 기준

- 로컬 세이브에 관장 배지 첫 획득이 저장되면 `gym_badge_earned`를 기록한다. 속성은 `badge`(전송값 `1 그레이배지(웅)` ~ `8 그린배지(비주기)`)와 `backfilled`(이전에 받은 배지를 앱 시작 시 보고했는지)다. 기존 가명 세이브 ID와 공통 이벤트 속성을 쓴다.
- 분석을 켠 앱이 이미 배지가 있는 세이브를 처음 열면 배지별로 보고한다. 받은 시각을 알 수 없으므로 이벤트 날짜는 보고 날짜다. 재대결 승리·패배·기권·저장 실패는 보고하지 않는다.
- 중복 방지와 집계는 [`boss_cleared`](2026-12-07-boss-clear-analytics.md)와 같다. 같은 설치에서 같은 세이브와 배지를 다시 보고하지 않고, 운영 집계는 `traffic_type=production`에서 배지별 고유 `distinct_id`를 센다. 8번째 관장 클리어 수는 `badge=8 그린배지(비주기)`의 고유 ID 수다.
- 저장 필드를 추가하거나 플레이를 바꾸지 않는다.

## 검증

- 2026-12-09: `AnalyticsRuntimeTests/gymBadgesAreBackfilledOnceAndANewBadgeAfterItsSave` — 기존 배지 7개는 한 번만 `backfilled=true`로 보고, 다시 열면 보고 없음, 비주기 승리 저장이 실패하면 보고 없음, 저장이 성공하면 `earth`를 `backfilled=false`로 한 번 보고. `AnalyticsRuntimeTests`, `AnalyticsValueLabelTests`, `AnalyticsTransitionTests` 30개 통과.
- 운영 이벤트는 이 변경이 포함된 버전부터 들어온다. 운영 Mixpanel 수집은 이번 변경에서 확인하지 않았다.
