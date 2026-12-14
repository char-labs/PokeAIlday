# Change spec: 게임 패널 크기를 브라우저처럼 조절

Status: Implemented
Owner: 사용자
Approval: 2026-12-14 사용자 요청("화면 크기 조절은 브라우저 조절처럼 수행하도록 수정해줘") 뒤 "⌘+/⌘−/⌘0 확대와 가장자리 자유 조절 둘 다" 선택
Current contract: [macOS 조작](../guides/macos-controls.md)
Related plan: 없음

## Change and acceptance

지금은 가장자리를 끌어 비율을 지킨 채 크기를 바꿀 수 있지만, 브라우저처럼 키로 확대·축소할 수 없다. 패널이 열려 있을 때 ⌘+/⌘−는 바탕화면 펫 크기를 바꾼다.

1. 패널이 열려 있을 때 `⌘+`(`⌘=`)·`⌘−`는 패널을 0.1배씩 확대·축소하고, `⌘0`은 기본 크기(1배)로 돌린다. 한도는 지금의 확대 범위와 화면 한도이고, 왼쪽 위 모서리는 그대로다. 한도에서는 아무것도 바뀌지 않는다. 바뀐 배율은 저장된다.
2. 가장자리·모서리 끌기는 지금처럼 게임 화면 비율을 지킨 채 패널 전체를 키우고 줄인다. 빈 여백은 만들지 않는다. 한쪽 가장자리만 끌 때 비율 때문에 함께 늘어나는 쪽이 화면 끝에 닿으면, 그 끝에서 멈추지 않고 패널을 화면 안쪽으로 밀어 계속 키운다(Dock 위 패널의 오른쪽을 끌면 위로 밀려 커진다).
3. 바탕화면 펫 크기는 우클릭 메뉴 **크게**·**작게**로 바꾼다. 메뉴 이름에서 단축키 표시를 뺀다.

바꾸지 않는 것: 화면 다시 배치(2026-11-18 결정대로 하지 않음), 패널 위치 규칙, 확대 범위와 화면 한도, 비율 유지 끌기.

결정 기록: 처음 구현(6c8b2e63)은 가장자리마다 너비·높이를 따로 바꾸고 남는 곳을 틀 색 여백으로 채웠다. 사용자가 실기 화면을 보고 "빈 여백이 있게 자유롭게는 하지 마"라고 반려해(2026-12-14) 비율 유지 끌기로 되돌렸다.

## Constraints and open decisions

- 웹 첫 화면의 펫 메뉴 미리보기(`apps/web/src/app/messages.ts`)는 이 변경이 출시될 때 "크게"·"작게"로 맞춘다. 배포된 앱과 달라지지 않게 지금은 두었다.

## Evidence and completion

- Targeted checks and acceptance evidence: `PetDisplayPreferencesTests`(단축키, 0.1배 단계·⌘0, 비율 유지 가장자리 끌기와 화면 끝에서 밀어내기 — 밀어내기를 빼면 실패, 저장), `HGSSGameShellMetricsTests.commandPlusAndZeroZoomTheOpenPanel`(⌘+ 한 단계·⌘0, 왼쪽 위 고정), `LocalizationTests`.
- Verification scope/date and skipped checks: 2026-12-14 QA Debug 앱(격리 홈, 번들 ID qadebug), 노트북 화면에서 시스템 마우스 이벤트로 끌기. 아래쪽이 Dock 위인 388×315 패널의 오른쪽을 200pt 끌자 위로 밀리며 588×477(비율 유지, 여백 없음), 위쪽을 150pt 내리자 아래를 고정한 채 404×328. ⌘+ 1.3배 432×351(아래가 화면 끝이라 위로 밀림), ⌘0 1배 332×270. 같은 날 세로 모니터(1배)에서 ⌘+ 세 번 1.1·1.2·1.3배, ⌘− 1.2배, ⌘0은 그 화면 최소 1.07배. 실제 손으로 끄는 확인은 사용자 몫으로 남김.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: `docs/guides/macos-controls.md` 패널·펫 크기 항목, 키보드 안내(`HGSSKeyboardHelp`) 줄.
- Unresolved follow-ups and their active destination: 웹 펫 메뉴 미리보기 문구(출시 때)
