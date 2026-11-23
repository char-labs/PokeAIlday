# 스타터 성장과 야생 조우 분석

- 상태: Implemented. 운영 Mixpanel 수신 확인 남음.
- 승인: 2026-11-23 사용자 요청으로 직전 제안의 스타터 종, 레벨 변화·원인, 조우 기여 구간·규칙 버전 수집 승인.
- 목적: 최초 선택과 레벨 도달 시간, 조우 빈도를 운영 앱 버전별로 비교해 XP와 조우 기준 조정에 사용한다.

## 수집 계약

| 이벤트                | 저장 성공 뒤 보내는 내용                                                                                                                                                                                                               |
| --------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `starter_selected`    | 기존 이벤트에 최초 도감 번호 `speciesId`와 `startingLevel` 추가.                                                                                                                                                                       |
| `starter_level_up`    | 최초 선택한 개체의 레벨 증가에만 `fromLevel`, `toLevel`, `growthSource` 전송. 원인은 `token`, `battle`, `other` 중 하나. 진화 등으로 지연 적용되어 원인을 확인할 수 없는 전이는 `other`.                                               |
| `encounter_available` | 로컬 조우에 `encounterRulesVersion`과 `desktopContribution` 추가. 데스크톱 비중 구간은 `token_only`(0%), `mostly_token`(0% 초과~25% 미만), `mixed`(25~75%), `mostly_desktop`(75% 초과~100% 미만), `desktop_only`(100%) 또는 `unknown`. |

스타터 개체 ID와 조우 기여 누계는 로컬 저장에만 둔다. 기여는 특성 보정 후 게이지에 실제 적립된 양을 기준으로 하며 가득 찬 게이지에 추가 시도한 양은 제외한다. 이전 저장의 누적 출처를 알 수 없으면 해당 조우를 `unknown`으로 기록하고 다음 게이지부터 새로 계산한다. 이전 저장에서 최초 스타터를 추정하거나 과거 이벤트를 재발행하지 않는다. 기존 XP와 조우 규칙, 이벤트 ID, 개인정보 경계를 유지한다.

SDK 기록기는 `eventSchemaVersion = 2`를 붙인다. 초기 `encounterRulesVersion`은 `local-v1`이며 조우 충전 규칙이 바뀌면 별도 버전을 사용한다. 위 분류 코드는 앱 내부 값이다. Mixpanel의 `growthSource`에는 ‘토큰’, ‘배틀’, ‘기타’를 보낸다. `desktopContribution`에는 표의 순서대로 ‘토큰만’, ‘토큰 위주’, ‘혼합’, ‘데스크톱 위주’, ‘데스크톱만’, ‘알 수 없음’을 보낸다.

## 구현·검증 체크리스트

- [x] `AnalyticsTransitionTests`와 `AnalyticsRuntimeTests`에서 신규 선택, 저장 후 성장, 진화, 배틀 중 비대표 스타터, 기존 저장의 미확인 스타터 검증.
- [x] `AnalyticsTransitionTests`에서 토큰·데스크톱 순수/혼합 조우, 저장 복원, 기존 진행률 미확인 처리 검증.
- [x] [제품 지표 명세](2026-11-09-product-value-metrics.md)와 [개인정보 안내](../operations/macos-privacy.md) 갱신.
- [x] `make macos-test`의 8개 실행과 Debug 앱 빌드, 변경 문서의 링크와 `git diff --check` 통과.
- [ ] 분석이 켜진 배포 빌드에서 운영 Mixpanel 수신 확인.
