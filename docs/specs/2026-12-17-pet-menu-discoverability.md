# Change spec: 펫 메뉴(우클릭)를 찾기 쉽게

Status: Implementing (2026-12-17 펫 페이지·새로 딱지·스위치로 바꿈, 실제 앱 확인 남음)
Owner: char-yb
Approval: 2026-12-17 사용자 — "앱에서 지금 우클릭으로 펫을 핸들링하는 것을 모르는 사람이 꽤 다반수야… 라운지 하단 좌석 NPC 추가해서 좌석에 랜덤 배치로 우클릭 가이드를 알려주는 NPC 하나 추가할거고", 이어서 제안 1~5에 "1~5까지 진행해보자. spec부터 작성하고 진행해줘". 같은 날 실제 앱 캡처를 보고 "설정 UI말고 펫을 핸들링하는 메뉴 UI에 버튼으로 새 페이지를 만드는건어때??", 안내의 빈 여백을 그림으로 채우는 제안에 "펫 페이지랑 그림 안내 묶어서 진행해줘". 그 결과에 "지금 만든거 너무 별로임… 게임 디자이너 시야를 가지고 한번 다시 디자인", 켠 값의 ▶에 "재생버튼에 가깝다고 생각하거든?? … On/Off 스위치가 되어야지", "이런 게 설정에도 있어서 모든 영역에 대해서 공통 컴포넌트로 리팩토링하고 수정해줘".
Current contract: [macOS 조작](../guides/macos-controls.md), [라운지 한 방](2026-12-01-lounge-one-room.md), [라운지 설정](2026-12-03-lounge-setting.md), [라운지 이용 분석](2026-12-11-lounge-usage-analytics.md)

## 문제

펫 고정·미니 펫·이름 표시·경험치 표시·크게·작게는 펫 우클릭 메뉴에만 있다. 앱은 Dock 아이콘이 없는 `LSUIElement` 앱이고 메뉴 막대 아이콘도 없어서, 우클릭을 모르면 이 기능들에 닿을 길이 없다. 메뉴를 얼마나 쓰는지 재는 이벤트도 없다. 라운지 켜기·끄기 스위치를 바꾼 사람이 8명(그중 1명은 테스트 기기로 보임, 2026-12-03~12-17 운영 Mixpanel)뿐인 것도 설정 화면에 오는 사람이 적다는 신호로 본다.

## 변경과 수용 기준

모든 경로는 같은 "펫 메뉴 항목"을 쓴다: 펫 고정, 미니 펫, 이름 표시, 경험치 표시(켜고 끄기), 크게, 작게. 값은 지금처럼 이 Mac의 `UserDefaults`에 저장되고, 어느 경로에서 바꿔도 다른 경로에 바로 보인다.

1. **측정: `pet_menu_used`.** 펫 메뉴 항목을 누를 때마다 하나 기록한다. 속성은 `item`(`pin`·`mini`·`name`·`experience`·`larger`·`smaller`·`open`·`quit`)과 `from`(`pet`: 펫 우클릭, `page`: 메인 메뉴의 펫 페이지, `menuBar`: 메뉴 막대) 둘뿐이다. 바꾼 뒤 값과 크기는 모든 이벤트에 붙는 펫 설정 속성으로 읽는다([펫 설정 분석](2026-12-17-pet-settings-analytics.md)). `meaningful_action`과 활성 사용자 정의는 바꾸지 않는다.
2. **라운지 좌석 손님.** 들어올 때마다 오는 고정 손님(TV 아이, PC 신사와 같은 상주) 하나를 더한다. 앞줄 의자 중 다른 손님이 오갈 수 없는 칸 (8, 11)·(10, 11)·(11, 11) 중 하나에 입장마다 무작위로 앉아 위를 보고, 돌아다니지 않으며, 말을 걸면 플레이어 쪽으로 돈다(D13 좌석 손님과 같은 동작). 그림은 아직 쓰지 않은 원작 통신방 사람 `lounge-actor-gsbabygirl1`. 대사는 다른 손님처럼 겪은 일로 말한다(해요체가 아닌 원작 말투). `lounge_facility_used`의 `facility`는 기존 `guide`(손님)로 센다.
3. **처음 알림: 안내 창 없이 「펫」 칸에서.** 따로 창을 띄워 막아 세우지 않는다. 포켓몬이 있는 모험에서 메인 메뉴의 「펫」 칸에 노란 **새로** 딱지(기존 **새 보스** 딱지와 같은 모양)를 붙이고, 펫 페이지를 한 번 열면 이 Mac에서 사라진다(`pet-page-seen`). 커서가 「펫」 칸에 있으면 아래 메시지 상자가 "바탕화면의 펫을 우클릭해도 열 수 있어요."를 보인다.
4. **메인 메뉴의 「펫」 페이지.** 메인 메뉴에서 **설정** 바로 앞에 「펫」 칸을 둔다(라운지 켬 8칸, 끔 10칸). 칸 그림은 지금 펫으로 나와 있는 포켓몬의 파티 아이콘이다. 탈의실처럼 왼쪽 무대에 펫을 바탕화면과 같은 계산(그림, 포켓몬별 크기 보정, 픽셀 격자, 크기, 이름표·경험치 막대)으로 세운다. 100% 펫이 무대 높이의 85%를 채우고 다른 크기는 그 비율대로 커지고 작아지며, 무대보다 크면 무대에 맞춰 줄인다. 펫 고정을 끄면 무대 위 펫이 바탕화면처럼 좌우로 걷고(30pt/초, 무대 비율로 줄여서, 끝에서 돌아섬) 8~20초에 한 번 걷던 방향으로 깡충 뛴다(웅크림 0.08초·공중 0.4초·28pt). 경험치 막대는 무대 밖으로 잘리지 않게 걷는 폭을 줄이고, 움직임 감소를 켜면 가운데에 서 있다. 제목 줄의 파티 아이콘은 그려진 픽셀 경계(`drawnBounds`)의 가운데를 칸 가운데에 맞춰 「펫」 글자와 세로 중심을 같게 한다. 오른쪽은 한 창 안의 「항목 이름 ··· 조작」 줄(공통 `HGSSOptionRow`): 펫 고정·미니 펫·이름 표시·경험치 표시는 스위치, 크기는 「크기 ··· 퍼센트」 줄 아래 창 너비를 채우는 슬라이더(양 끝 그림 없이, 0.25 단계로 붙고 50%~300%는 그대로, 끄는 동안 무대가 바로 바뀌고 손을 놓을 때 방향대로 `larger`·`smaller` 한 번 기록). 커서는 줄 전체를 표시하고 `↑`·`↓`로 움직이며 마지막 줄 다음이 **돌아가기**다. `Enter`는 스위치를 뒤집고(크기 줄은 크게), `←`는 끄기·`→`는 켜기(이미 그 값이면 아무것도 하지 않음), 크기 줄에서는 작게·크게다. 아래 메시지 상자는 "바탕화면의 펫을 우클릭해도 바꿀 수 있어요.".
5. **메뉴 막대 아이콘.** 메뉴 막대에 아이콘 하나(SF Symbol `pawprint.fill`, 템플릿)를 둔다. 누르면 메뉴: **게임 열기** · 펫 고정 · 미니 펫 · 이름 표시 · 경험치 표시(켜진 것은 체크) · 크게 · 작게 · **종료**. **게임 열기**는 펫을 클릭한 것처럼 게임 패널을 연다(이미 열려 있으면 그대로 둔다). 포켓몬이 없으면 펫 항목은 흐리게 둔다(우클릭 메뉴와 같다).

6. **켠 값 표시는 공통 컴포넌트로.** ▶는 원작에서 커서 표시라 켠 값에 붙이면 재생 버튼처럼 읽힌다. 켜고 끄는 값은 `HGSSSwitchRow`(이름 ··· 픽셀 스위치 한 줄, 켜지면 손잡이가 오른쪽·초록, 줄 어디를 눌러도 뒤집힘), 여럿 중 하나는 `HGSSChoiceButton`(앞의 등이 금색으로 켜짐)을 쓴다. 펫 페이지, 설정의 언어·배틀 대기 화면·라운지가 모두 이것을 쓴다. 설정의 라운지는 [켜기][끄기] 두 칸에서 스위치 한 칸이 된다(`Enter`로 뒤집기, `←` 끄기, `→` 켜기).

비목표: 우클릭 메뉴 항목 추가·순서 변경, 펫 드래그에 반응하는 안내(펫 창 계층에서 드래그 끝을 알려 줄 통로가 없어 이번에는 하지 않음), 라운지 켜기·끄기 스위치 제거(이 변경 뒤 설정 방문과 `pet_menu_used`의 `from` 분포를 보고 다시 정한다).

## 제약과 결정

- 개인정보: `pet_menu_used`는 항목 이름과 경로만 보낸다(펫 설정 다섯 값은 모든 이벤트의 상위 속성). QA 실행·운영/개발 프로젝트 분리는 다른 분석 이벤트와 같다.
- ⌘ 숫자 단축키는 메뉴 순서를 따른다. 「펫」이 설정 앞에 들어가 라운지를 켜면 설정이 ⌘7에서 ⌘8로 바뀌고, 끄면 10번째 칸인 설정에는 숫자 단축키가 없다(방향키로는 닿는다). 라운지를 끈 사람이 적어(2026-12-17 기준 2명) 받아들인다.
- 원작 시작 메뉴에는 펫 칸이 없다. 그림은 새로 그리지 않고 원작 파티 아이콘을 쓴다.
- 메뉴 막대 아이콘은 화면에 늘 보이는 요소다(원작에 없는 앱의 선택). 끄는 설정은 두지 않는다.
- 크기 단계는 펫 그림에 맞춰 건너뛰는 기존 규칙(`PetDisplayPreferences.stepPetScale`)을 모든 경로가 같이 쓴다. 메뉴 막대·설정은 펫 화면에 명령을 보내 펫 화면이 계산한다.
- 라운지 좌석 손님은 원작에 없다. 원작에 앉은 그림이 없어 D13처럼 선 그림을 의자 칸에 둔다.
- 처음 알림은 딱지와 메시지 상자 문구뿐이라 새 화면 플래그가 없고, 다른 질문·결과 화면과 겹치지 않는다.

## 검증 계획

- App: `AnalyticsRuntimeTests` — `pet_menu_used`의 이름과 속성 둘.
- Presentation: 좌석 손님이 세 칸 중 하나에 앉고 위를 보며 다른 손님 범위와 겹치지 않음, 말 걸면 돌아봄과 대사. ⌘ 숫자로 펫 페이지를 열면 본 것으로 남고, `→`(이미 켬)는 아무것도 바꾸지 않고 `Enter`가 펫 고정을 뒤집어 `from: page`로 남으며, `↓`로 **돌아가기** 뒤 메뉴 커서가 「펫」에 있음. 설정 라운지 스위치의 `Enter`·`←`·`→`. 메인 메뉴 칸 순서(라운지 켬·끔). 렌더 `pet-page.png`·`settings-language-*.png`(한·영).
- 실제 앱: 메뉴 막대 아이콘과 메뉴, **게임 열기**, 체크 표시가 설정·우클릭과 맞는지.

## Evidence

- 2026-12-17 첫 구현(설정 「펫」 묶음, 새로워진 점 틀을 그대로 쓴 글 안내)은 실제 앱 캡처에서 「펫」이 설정 깊이 묻히고 안내 가운데가 비어 위 3·4번으로 바꿨다. 아래 첫 구현 기록 중 설정 「펫」·안내 렌더 항목은 바뀐 화면으로 다시 채운다.

- 2026-12-17 두 번째 안(그림 안내 창, 켜기/끄기 두 버튼에 ▶)도 반려되어 위 3·4·6번으로 바꿨다. 새 파일 `PetPage.swift`, `HGSSOptionControls.swift`(`HGSSSwitchButton`·`HGSSSwitch`·`HGSSChoiceButton`). `PetSettingRow.swift`·`PetMenuHint.swift`는 지웠다. 테스트 `GymBattlePresentationTests.thePetPageChoicesChangeOnlyWhatTheySay`·`settingsTurnTheLoungeOff`, `LocalSettingsRowTests`, `localizedScreensRenderOffscreen` 통과(같은 실행에서 시간 기반 배틀 테스트 3개가 실패했고, 2개는 단독 재실행에서 통과, `battlePotionFillsTheCardBeforeTheNextInputUsesIt`는 건드리지 않은 `RecoveryItemPanel`의 0.6초 대기 테스트로 단독에서도 실패). 렌더 `ko/en-pet-page.png`에서 영어 [작게][크게]가 "S…"·"L…"로 잘려 [−][+]로 바꿨다.
- 구현(2026-12-17): `PetMenu.swift`(`PetMenuItem`, `PetMenuCommand`, `PetView.performPetMenu` — 우클릭·설정·메뉴 막대가 모두 이 함수를 거친다), `PetSettingRow.swift`·`LocalSettingsRow.pet`, `PetMenuHint`(`HGSSVersionNoticeView`에 제목·부제를 받게 넓힘, `pet-menu-hint-seen`), `LoungeGuide.petMenuHelper`·`LoungeWanderer.helperSeats`·`petMenuHelper(seat:)`, App `PetMenuBarItem.swift`, `TokenUsageStore.recordPetMenu`(`pet_menu_used`, Mixpanel 값 라벨 `item`·`from`).
- 좌석 손님 첫 대사는 사용자 지정 문구 "바탕화면에 있는 펫을\n우클릭해 본 적 있어?"(2026-12-17, 다른 문구와 같게 "우클릭"으로 통일).
- 테스트: `AnalyticsRuntimeTests.petMenuItemsRecordTheItemAndThePath`(20개 통과), `LoungeOneRoomTests.thePetMenuGirlSitsOnAFreeSeatEachVisit`, `GymBattlePresentationTests.thePetMenuHintShowsOnceAndSettingsUnpinThePet`, `LocalSettingsRowTests.rowsFollowTheScreenOrder`, 설정 방향키 수를 바꾼 `settingsTurnTheLoungeOff`·`settingsSwitchToTheClassicWaitingScreen`. `PetPresentation` 전체 924개를 낮은 우선순위(`taskpolicy -b`)로 돌려 안내에 막힌 4개를 고친 뒤 다시 돌린 5개 스위트 55개 중 타이밍 테스트 3개(`theFirstVisitNoteShowsOnceTheEntryHasFadedIn`, `battlePotionFillsTheCardBeforeTheNextInputUsesIt`, `theBattleResultStaysThroughAPartyChangeOrADoubleClick`)만 실패했고, 이 3개는 보통 우선순위에서 통과했다. `PokeAIlday` Debug 빌드 성공.
- 렌더: `HGSSVisualAuditTests` `ko/en-pet-menu-hint.png`(넘침 없음), `ko/en-settings-language-system.png`(펫 묶음, 영어 버튼 한 줄).
- 영어 확인(2026-12-17): `POKEAILDAY_RENDER_LANGUAGE=en`으로 `LoungeOneRoomTests`와 `localizedScreensRenderOffscreen` 19개가 한·영 모두 통과했다. 좌석 손님 세 쪽은 한·영 모두 메시지 상자 두 줄 안에 들어가고(쪽마다 임시 렌더로 확인한 뒤 지움), `lounge-pet-menu-girl.png`(한·영)에서 (10, 11) 의자의 손님 그림이 보인다. 영어 처음 안내·설정 「펫」 버튼도 넘치지 않는다.
- 보지 못한 것: 실제 앱의 메뉴 막대 아이콘·메뉴·**게임 열기**, 우클릭 메뉴 체크와 설정 ▶의 실시간 일치, 라운지 좌석 손님 대화 화면(실제 앱), `make ui-check` 전체, `PetPresentation` 전체를 고친 뒤 한 번 더 돌리기.
