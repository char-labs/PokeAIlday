# 펫 크기·스위치 값과 그에 따른 리텐션 분석

- 상태: Implemented (2026-12-17 테스트·Debug 빌드·로컬 캡처, 운영 Mixpanel 수신 확인 남음)
- 요청: 2026-12-17 사용자 — "사용자마다 펫 스위치로 어떤 행동을 했는 지 믹스패널 이벤트를 달아서 추적할 수 있게 이벤트 심어줘. 크기는 몇%인지, 어떤 스위치들을 on/off 했고, 그 스위치나 크기에 따른 리텐션은 어떻게 되는 지 측정해서 다음 액션 아이템을 도출할 수 있게"
- 대체: [펫 메뉴를 찾기 쉽게](2026-12-17-pet-menu-discoverability.md)의 "켜고 끈 뒤 값은 보내지 않는다"를 이 스펙이 대체한다.
- 관련: [초기 제품 가치 지표](2026-11-09-product-value-metrics.md), [라운지 켜기·끄기 설정](2026-12-03-lounge-setting.md)

## 동작

1. 앱이 보내는 **모든 이벤트**(SDK 자동 이벤트 `$ae_session`·`$ae_first_open` 포함)에 지금 쓰는 펫 설정을 Mixpanel 상위 속성(super property)으로 붙인다.

| 속성 | 표시 이름 | 값 | 기본값 |
| --- | --- | --- | --- |
| `petScalePercent` | 펫 크기(%) | 정수, 50~300(25 단위) | 100 |
| `petPinned` | 펫 고정 | bool | true |
| `petMini` | 미니 펫 | bool | false |
| `petShowsName` | 이름 표시 | bool | true |
| `petShowsExperience` | 경험치 표시 | bool | true |

2. 값은 이벤트를 기록하기 직전마다 이 Mac의 `UserDefaults`에서 다시 읽어 등록한다. SDK의 `registerSuperProperties`와 `track`은 같은 직렬 큐를 거치므로 등록한 값이 바로 뒤 이벤트에 실린다.
3. `pet_menu_used`는 바꾼 **뒤**에 기록되므로, 이 이벤트의 위 속성이 곧 바뀐 결과다. 예: `item = mini`이고 `petMini = true`면 미니 펫을 켠 것, `item = larger`이고 `petScalePercent = 150`이면 150%로 키운 것. 그래서 `pet_menu_used` 자체의 속성(`item`·`from`)은 늘리지 않는다.
4. 같은 다섯 값을 사용자 프로필에도 `people.set`으로 남긴다. 실행해서 프로필을 확인한 직후 한 번, 그 뒤에는 값이 바뀐 다음 이벤트에서만 보낸다. 프로필 값은 그 사용자가 **마지막으로 쓴 설정**이다.
5. `token_growth_daily`·`token_growth_window`는 지난 기간을 나중에 보내므로, 다섯 값을 `null`로 덮어 보낸다. 그 기간에 쓴 설정을 알 수 없어서, 틀린 값을 싣는 대신 "값 없음"으로 둔다.
6. `eventSchemaVersion`을 5로 올린다. 5 이상 이벤트에만 펫 설정 속성이 있다.

## 제약과 결정

- 개인정보: 펫 표시 설정 다섯 값만 보낸다. 펫 위치, 창 크기, 포켓몬 종류는 보내지 않는다. QA 실행·운영/개발 프로젝트 분리는 다른 분석 이벤트와 같다.
- `meaningful_action`과 활성 사용자 정의는 바꾸지 않는다.
- 프로필 속성은 QA 실행(`POKEAILDAY_ANALYTICS_QA=1`)에서는 보내지 않는다. 기존 `profileOrigin` 프로필 속성과 같은 규칙이다.

## 분석 방법(Mixpanel)

리포트는 모두 `eventSchemaVersion ≥ 5`로 거른다.

| 질문 | 리포트 | 설정 |
| --- | --- | --- |
| 사용자들의 펫 크기는 몇 %인가 | Insights | `startup_result`, 고유 사용자, `petScalePercent`로 분해, 최근 7일 |
| 스위치별 켠 사람 비율 | Insights | `startup_result`, 고유 사용자, `petPinned`·`petMini`·`petShowsName`·`petShowsExperience` 각각으로 분해 |
| 누가 무엇을 켜고 껐나 | Insights | `pet_menu_used`, `item` × 해당 속성(예: `item = mini` × `petMini`), `from`으로 경로 비교 |
| 설정에 따른 리텐션 | Retention | A `startup_result`, B `meaningful_action` 또는 `startup_result`, **사용자 속성** `petScalePercent`·스위치로 분해(마지막으로 쓴 설정) |
| 그때 쓰던 설정에 따른 리텐션 | Retention | 같은 A·B, **이벤트 속성**(A 시점 값)으로 분해. 날짜 범위는 이 변경이 담긴 버전의 배포일 이후로 잡는다 |
| 설정을 만진 사람과 안 만진 사람 | Retention | 코호트 "`pet_menu_used`를 한 번이라도 함" vs 아닌 사람, 같은 A·B |

- 새 사용자의 첫 실행은 모두 기본값이라, 이벤트 속성으로 나누면 한 칸에 몰린다. 설정을 바꾼 뒤의 상태로 나누려면 사용자 속성을 쓴다. 사용자 속성은 이 버전을 한 번 이상 실행한 사용자에게만 있다.
- 다음 행동을 정하는 기준(예시):
  - 대부분 100%·기본 스위치 그대로이고 `pet_menu_used`도 적다 → 펫 메뉴 노출을 더 늘린다.
  - 특정 크기나 미니 펫 쪽 리텐션이 뚜렷이 높고 표본이 충분하다(구간별 30명 이상) → 기본값이나 첫 안내를 그 설정 쪽으로 바꾸는 스펙을 따로 낸다.
  - 펫 고정을 끈(걸어 다니는) 사람의 리텐션이 낮다 → 걷기 동작이 방해되는지 확인한다.
  - 상관일 뿐 인과가 아니므로, 기본값을 바꾸기 전에 A/B 또는 전후 비교로 확인한다.

## 검증

- `AnalyticsRuntimeTests.everyEventCarriesTheCurrentPetSettings`: 기본값 다섯 개, 그리고 크기 175%·고정 끔·미니 켬·이름 끔으로 바꾼 값을 그대로 읽는다.
- 로컬 캡처 서버([분석 전송 검증](../qa/2026-11-11-analytics-delivery.md)의 QA 번들): 이벤트마다 다섯 값이 실리고, 프로필에 `$set`이 한 번 간다.

## 증거

- 테스트(2026-12-17): `GameSyncClientTests/AnalyticsRuntimeTests`·`AnalyticsValueLabelTests` 23개 통과. `PokeAIlday` Debug 빌드 성공.
- 로컬 캡처(2026-12-17, Debug QA 번들 `com.pokeailday.macos.analytics-qa`, 앞의 QA 문서 절차, 미리 크기 150%·미니 펫 켬 저장, 클릭 없이 실행만): `$identify`·`startup_result`·`app_first_ui_opened`·`$ae_first_open`·`meaningful_action` 다섯 건 모두 `petScalePercent: 150`, `petMini: true`, 나머지 세 값 `true`, 앱 이벤트는 `eventSchemaVersion: 5`. 프로필 `$set`은 같은 다섯 값으로 한 번만 갔고, 그 뒤 이벤트에서는 다시 가지 않았다. 확인 뒤 QA 세이브·큐·설정을 지웠다.
- 보지 못함: 운영 Mixpanel 프로젝트의 실제 수신과 Lexicon 표시, 실행 중 설정을 바꾼 뒤의 두 번째 `$set`, 성장 요약 이벤트의 `null` 값(지난 기간 요약은 기다려야 나옴).
