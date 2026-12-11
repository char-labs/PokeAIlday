# 라운지 입장·시설 이용 분석

- 상태: Implementing
- 요청: 2026-12-11 사용자 — "라운지 입장이나 시설 사용을 재려면 새 이벤트 추가 작업 진행"
- 배경: 운영 Mixpanel의 라운지 이벤트는 `lounge_setting_changed`뿐이라, 설정을 바꾸지 않은 사용자가 라운지에 들어갔는지, 들어가서 무엇을 썼는지 알 수 없다(2026-12-11 분석: 0.3.4 이상 사용자 38명 중 설정을 바꾼 사람 7명).
- 관련: [라운지 켜기·끄기 설정](2026-12-03-lounge-setting.md), [라운지 한 방](2026-12-01-lounge-one-room.md), [초기 제품 가치 지표](2026-11-09-product-value-metrics.md)

## 동작

1. 메뉴에서 **라운지**를 고르면 `lounge_entered` 하나를 기록한다. 속성은 없다. 상점·PC·통신·BP 교환 화면을 닫고 라운지로 돌아오는 것은 새 입장이 아니다.
2. 라운지 안에서 시설이나 사람에게 말을 걸면(`Enter`·`Space`·마우스로 그 앞 칸을 누름) `lounge_facility_used` 하나를 기록한다. 속성은 `facility` 하나다.

| `facility` | Mixpanel 값 | 시설 |
| --- | --- | --- |
| `heal` | 회복 | 포켓몬센터 회복 카운터 |
| `shop` | 상점 | 프렌들리숍 점원 |
| `drinks` | 자판기 | 자판기 |
| `pc` | PC | PC |
| `tv` | TV | TV 뉴스 |
| `trade` | 교환 코너 | 통신 교환 카운터 |
| `battle` | 대전 코너 | 통신 대전 카운터 |
| `exchange` | BP 교환소 | 배틀프런티어 BP 교환 카운터 |
| `guide` | 손님 | 꿀팁을 주는 라운지 손님 |

3. 말을 건 순간에 센다. 회복이 아직 충전 중이거나, 상점에서 아무것도 사지 않거나, 교환 코너에서 **아니요**를 골라도 한 번이다. 실제 구매·회복·교환 결과는 이 스펙의 범위가 아니다.

## 제약과 결정

- 개인정보: 시설 종류 외에 아무것도 보내지 않는다. 말 건 손님의 종류, 위치, 머문 시간도 보내지 않는다.
- `meaningful_action`(의미 있는 행동)과 활성 사용자 정의는 바꾸지 않는다. 라운지 입장·시설 이용은 별도 이벤트로만 본다. 지표에 넣을지는 실제 분포를 본 뒤 따로 정한다.
- 라운지를 끈 사용자는 메뉴에서 상점·PC·통신을 바로 열므로 이 이벤트가 생기지 않는다. 라운지를 끈 사람과 켠 사람의 시설 이용을 비교할 수는 없다.
- 이벤트는 다른 분석 이벤트처럼 운영·개발 프로젝트를 나누고, QA 실행 규칙을 그대로 따른다.

## 검증

- `AnalyticsRuntimeTests.loungeVisitsAndFacilitiesRecordTheirNames`: 두 이벤트의 이름과 속성.
- `LoungeOneRoomTests.talkingToAFacilityReportsItOnce`: 오프스크린 라운지에서 회복 카운터 앞에 서서 `Enter`를 누르면 `heal`이 한 번 보고된다.
- `GymBattlePresentationTests.openingTheLoungeFromTheMenuRecordsOneVisit`: 메뉴에서 라운지를 열면 입장이 한 번 기록된다.

## 증거

- 테스트(2026-12-11): 위 세 테스트와 기존 `settingsTurnTheLoungeOff` 통과. `PetPresentation` 전체 902개, `GameSyncClientTests/AnalyticsRuntimeTests` 18개 통과.
- 보지 못함: 연결 코드를 뺀 상태에서 새 테스트가 실패하는지, 실제 앱 실행, Mixpanel에 실제로 들어간 이벤트.
