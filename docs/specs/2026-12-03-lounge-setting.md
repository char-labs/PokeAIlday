# 라운지 켜기·끄기 설정

- 상태: Implementing (실제 앱 확인 남음)
- 요청: 2026-12-03 사용자 — "이제 라운지도 활성화 진행할거야. 대신 설정에 라운지 비활성화도 할 수 있게, 스위치 형식으로 업데이트 위에", "라운지 입장 시 라운지 비활성화를 설정에서 할 수 있다는 일회성 대화를 해주고, 라운지는 활성화 상태로", "라운지 활성화 여부에 대한 믹스패널 이벤트 추가"
- 대체: 2026-12-01의 "라운지를 릴리스에서 숨긴다"(코드 상수 `showsLounge = false`)를 이 설정이 대체한다.
- 관련: [라운지 한 방](2026-12-01-lounge-one-room.md), [배틀 대기 화면 테마](2026-12-03-encounter-waiting-theme.md)

## 동작

1. 라운지는 기본으로 켜져 있다. 메뉴는 **포켓몬 · 배틀 · 가방 · 라운지 · 배지 · 트레이너 카드 · 설정**이고, 상점·PC·통신은 라운지의 카운터에서 연다.
2. 로컬 **설정**에서 언어 바로 아래에 **라운지** 스위치가 있다.
3. 끄면 라운지를 숨기기 전의 메뉴(**포켓몬 · 배틀 · 가방 · 프렌들리숍 · 배지 · PC · 트레이너 카드 · 통신 · 설정**)로 바로 바뀌고, 상점·PC·통신 화면을 닫으면 메인 메뉴로 돌아간다. 다시 켜면 라운지 메뉴로 돌아간다. 값은 이 Mac에만 저장한다(`loungeEnabled`).
4. 방향키로 언어 다음에 라운지, 근처 통신 설정, 업데이트 확인으로 이동한다. 라운지에서 `Enter`로 전환하고 `←`로 끄거나 `→`로 켠다.
5. 라운지에 처음 들어가면 첫 방문 안내 끝에 "라운지를 사용하고 싶지 않다면\n설정에서 끌 수 있어요."가 한 쪽 더 나온다. 안내는 이 Mac에서 한 번만 나온다. 이전 안내를 본 Mac도 새 안내를 한 번 보도록 저장 키를 `lounge-intro-seen-v2`로 바꾼다.

## 분석

- 켜기·끄기를 바꿀 때마다 `lounge_setting_changed` 이벤트 하나를 기록한다. 속성은 `enabled`(바꾼 뒤 값, bool)뿐이다. 이미 고른 쪽을 다시 고르면 기록하지 않는다.
- 한계: 설정을 바꾸지 않은 사용자는 기본값(켜기)을 쓰지만 이벤트가 없다. 끈 사용자 수는 "끈 사용자 − 다시 켠 사용자"로 읽는다. 실행할 때마다 현재 값을 보내는 프로필 속성이 필요하면 따로 정한다.

## 검증

- `MainMenuAttentionTests.settingsIsTheLastMenuItem`: 켠 상태와 끈 상태의 메뉴 순서와 라운지 화면 여부.
- `GymBattlePresentationTests.settingsTurnTheLoungeOff`: 설정에서 방향키만으로 **끄기**까지 가서 `Enter`로 고르면 값이 저장되고 이벤트가 한 번 기록되며, 메뉴가 라운지 없는 순서로 바뀐다.
- `AnalyticsRuntimeTests.turningTheLoungeOffRecordsTheChoice`: 이벤트 이름과 속성 하나만 보낸다.
- `HGSSVisualAuditTests`의 설정 렌더에 라운지 줄이 들어간다(`make ui-check`, `make macos-audit-en`).

## 증거

- 테스트(2026-12-03): `PetPresentation` 전체 858개 중 857개 통과. 실패 1개(`BattleLearningVisualTests.levelUpStatsUseTheOriginalWindowAndTheDialogueFace`)는 단독 실행에서 통과했고 이 변경과 관계없다. `GameSyncClientTests/AnalyticsRuntimeTests` 14개, `LocalizationTests` 11개, `make ui-check` 236개 통과. 한국어·영어 설정 렌더에서 라운지 줄이 넘치지 않는다.
- 실제 앱(2026-12-03, Debug, 사용자 Debug 설정): 설정 값이 없는 상태에서 메뉴에 **라운지**가 있고, 라운지에 들어가면 첫 방문 안내 세 쪽 중 마지막 쪽에 설정 안내가 나왔다. 설정에서 방향키로 **끄기**를 고르자 `loungeEnabled`가 `false`로 저장되고 메뉴가 프렌들리숍·PC·통신이 있는 순서로 바뀌었다. 확인 뒤 값을 지워 기본값(켜기)으로 되돌렸다.
- 보지 못함: Mixpanel에 실제로 들어간 이벤트(테스트의 기록기로만 확인), 영어 첫 방문 안내 렌더.
- [설정 조작](../guides/macos-controls.md)에 따라 목록이 방향키 커서를 따라 스크롤된다.
