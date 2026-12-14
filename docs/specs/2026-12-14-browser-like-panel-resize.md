# Change spec: 게임 패널 크기를 브라우저처럼 조절

Status: Implemented
Owner: 사용자
Approval: 2026-12-14 사용자 요청("화면 크기 조절은 브라우저 조절처럼 수행하도록 수정해줘") 뒤 "⌘+/⌘−/⌘0 확대와 가장자리 자유 조절 둘 다" 선택
Current contract: [macOS 조작](../guides/macos-controls.md)
Related plan: 없음

## Change and acceptance

지금은 가장자리를 끌면 비율을 유지한 채 패널 전체가 커지고 줄어든다. 패널이 열려 있을 때 ⌘+/⌘−는 바탕화면 펫 크기를 바꾼다.

1. 패널이 열려 있을 때 `⌘+`(`⌘=`)·`⌘−`는 패널을 0.1배씩 확대·축소하고, `⌘0`은 기본 크기(1배)로 돌린다. 한도는 지금의 확대 범위와 화면 한도이고, 왼쪽 위 모서리는 그대로다. 한도에서는 아무것도 바뀌지 않는다.
2. 가장자리를 끌면 그 방향만 바뀐다. 왼쪽·오른쪽은 너비, 위·아래는 높이만, 모서리는 둘 다 바꾼다. 게임 화면은 DS 비율을 지킨 채 창에 맞는 가장 큰 크기로 가운데에 그리고, 남는 곳은 패널 틀 색 여백으로 채운다.
3. 창 크기는 최소 크기(지금의 최소 확대)보다 작아지지 않고, 사용 가능한 화면 영역을 넘지 않는다. 게임 화면 배율은 확대 범위 상한을 넘지 않는다.
4. 놓으면 그때 게임 화면 배율을 확대 비율로 저장한다(메뉴와 배틀이 함께 쓴다). 끈 창 크기는 패널이 열려 있고 같은 화면(메뉴/두 화면)인 동안만 유지한다. 다시 열거나 메뉴와 배틀을 오가거나 ⌘+/⌘−/⌘0을 누르면, 여백 없이 저장된 배율에 맞는 크기가 된다.
5. 바탕화면 펫 크기는 우클릭 메뉴 **크게**·**작게**로 바꾼다. 메뉴 이름에서 단축키 표시를 뺀다.

바꾸지 않는 것: 화면 다시 배치(2026-11-18 결정대로 하지 않음), 패널 위치 규칙, 확대 범위와 화면 한도.

## Constraints and open decisions

- 웹 첫 화면의 펫 메뉴 미리보기(`apps/web/src/app/messages.ts`)는 이 변경이 출시될 때 "크게"·"작게"로 맞춘다. 배포된 앱과 달라지지 않게 지금은 두었다.

## Evidence and completion

- Targeted checks and acceptance evidence: `PetDisplayPreferencesTests`(단축키, 0.1배 단계·⌘0, 가장자리별 프레임·최소·화면 한도, 창에 맞는 배율, 저장), `HGSSGameShellMetricsTests.panelResizesLikeABrowserWindow`(넓힌 창 유지·배율 저장, ⌘+ 뒤 창이 게임 화면에 맞음), `LocalizationTests`.
- Verification scope/date and skipped checks: 2026-12-14 QA Debug 앱(격리 홈, 번들 ID qadebug), 세로 모니터(1배)에서 ⌘+ 세 번 355→366→399→432pt(1.1·1.2·1.3배, 왼쪽 위 고정), ⌘− 1.2배, ⌘0은 이 화면 최소 1.07배. 여백 그림은 오프스크린 렌더(넓은 창·높은 창)로 확인. 합성 드래그는 사용자 정의 가장자리 조절을 움직이지 않아 실제 마우스 끌기는 보지 못함.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: `docs/guides/macos-controls.md` 패널·펫 크기 항목, 키보드 안내(`HGSSKeyboardHelp`) 줄.
- Unresolved follow-ups and their active destination: 웹 펫 메뉴 미리보기 문구(출시 때)
