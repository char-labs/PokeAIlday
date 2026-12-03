# 이로치 출현·포획 분석

- 상태: Implementing (실제 앱 확인 남음)
- 요청: 2026-12-03 사용자 — "누군가 이로치를 잡을 수도 있으니까, 이로치 포켓몬 출현, 출현된 이로치 포획에 대한 믹스패널 이벤트도 추가해줘"
- 관련: [제품 가치 지표](2026-11-09-product-value-metrics.md), [스타터 성장과 야생 조우 분석](2026-11-23-progression-analytics.md)

## 이벤트

| 이벤트 | 발생 시점 | 속성 |
| --- | --- | --- |
| `shiny_encounter_available` | 이로치 야생 조우가 세이브에 저장될 때, `encounter_available`과 함께 | `speciesId`(도감 번호), `encounterId` |
| `shiny_capture_completed` | 이로치 야생 포켓몬 포획이 저장될 때, `capture_completed`와 함께 | `speciesId` |

- 일반 포켓몬은 두 이벤트를 남기지 않는다. 기존 `encounter_available`·`capture_completed`는 그대로다.
- 닉네임, 개체값, 게임 안 포켓몬 ID는 보내지 않는다. 출현에서 포획까지는 `encounterId`와 같은 세이브의 `capture_completed` 순서로 잇는다.
- 로컬 모드 이벤트 경로(`AnalyticsTransition`)만 쓴다. 저장이 실패한 전이는 다른 이벤트처럼 기록하지 않는다.

## 검증

- `AnalyticsTransitionTests.shinyEncounterAndCaptureAreRecorded`: 일반 조우는 이벤트가 없고, 이로치 조우는 종 번호와 조우 ID, 마스터볼 포획은 종 번호를 남긴다.
- 남은 것: 실제 앱에서 Mixpanel 수신 확인.
