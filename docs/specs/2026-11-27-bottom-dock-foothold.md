# Change spec: 하단 Dock 위 걷기

Status: Implemented — 2026-11-27 사용자 요청("Dock을 좌우가 아닌 하단인 경우 Dock 크기에 맞춰서 Dock 위를 돌아다닐 수 있도록 해줘"). 폭은 설정값으로 추정, Dock 끝에서는 화면 바닥으로 떨어지기(같은 날 선택).
Owner: char-yb
Current contracts: [macOS 조작](../guides/macos-controls.md#창-위치와-크기), [창 위 걷기](2026-11-22-desktop-pet-walking.md), [낮은 창 발판 제외](2026-11-27-low-window-footholds.md)

## 변경과 수용 기준

1. Dock이 화면 아래에 보이면(자동 숨김이 아니면) Dock 선반을 하나의 발판으로 쓴다. 폭은 Dock 크기에 맞추고 화면 가운데에 놓는다.
2. Dock 옆의 바닥은 화면 맨 아래다. Dock 위를 걷던 펫은 창 모서리처럼 가끔 Dock 끝을 지나 바닥으로 떨어지고, 바닥에서는 Dock 옆면에서 돌아선다. Dock 뒤로 들어가지 않는다.
3. 위에서 떨어지는 펫은 Dock 위에 착지한다. Dock은 모든 창보다 앞에 있으므로, Dock에 가려진 창 윗변은 발판이 아니다.
4. Dock이 왼쪽·오른쪽에 있거나 자동 숨김이면 지금처럼 Dock을 뺀 영역의 바닥을 쓴다.

## Dock 폭 추정 (손쉬운 사용 권한 없음)

- `com.apple.dock` 설정에서 아이콘 크기(`tilesize`), 고정 앱(`persistent-apps`), 폴더·스택(`persistent-others`), 최근 앱 표시(`show-recents`, `recent-apps`)를 읽는다. 고정되지 않은 실행 중인 일반 앱을 더하고, Finder와 휴지통을 1개씩 더한다.
- 폭 = 타일 수 + 구분선 0.45타일 + 선반 여백 0.42타일. 화면보다 길면 Dock처럼 타일을 줄인다. 2026-11-27 손쉬운 사용 API로 잰 값(타일 36개, 구분선 2개, 27.3pt로 줄어든 선반 1019pt)과 맞췄다.
- 한계: 최소화한 창, 확대 효과, 최근 앱 개수 규칙은 반영하지 않아 몇 타일만큼 어긋날 수 있다. Dock 높이는 화면의 사용 가능 영역에서 정확히 읽는다.

## Evidence

- `DockFoothold`(`FloatingPetPanel.swift`), `FloatingPetPanelTests.dockShelfWidthFollowsTilesAndShrinksToFit`. DesktopPetWindow 테스트 12개 통과.
- 하지 않은 것: 하단 Dock에서 실제 앱 확인(사용자 선택으로 생략, 확인한 Mac은 Dock이 왼쪽). 걷기 단계 자체(Dock 착지, 바닥에서 돌아서기)를 재는 테스트는 없다.
