# Change spec: 하단 Dock 위 걷기

Status: Implemented — 2026-11-27 사용자 요청("Dock을 좌우가 아닌 하단인 경우 Dock 크기에 맞춰서 Dock 위를 돌아다닐 수 있도록 해줘"). 폭은 설정값으로 추정, Dock 끝에서는 화면 바닥으로 떨어지기(같은 날 선택).
Owner: char-yb
Current contracts: [macOS 조작](../guides/macos-controls.md#창-위치와-크기), [창 위 걷기](2026-11-22-desktop-pet-walking.md), [낮은 창 발판 제외](2026-11-27-low-window-footholds.md)

## 변경과 수용 기준

1. Dock이 화면 아래에 보이면(자동 숨김이 아니면) Dock 선반을 하나의 발판으로 쓴다. 폭은 Dock 크기에 맞추고 화면 가운데에 놓는다.
2. Dock 옆의 바닥은 화면 맨 아래다. Dock 위를 걷던 펫이 한 걸음 도중에 Dock 끝에 닿으면(더 가려던 참이면) 옆 바닥으로 점프해 내려간다. 옆에 바닥이 없으면 돌아선다. 바닥에서는 몸 전체가 Dock 밖에 있고, Dock 쪽으로 걸어 옆면에 닿으면 Dock 위로 점프해 올라간다. Dock 끝을 걸어 지나 떨어지는 창 모서리 동작은 Dock에는 쓰지 않는다.
   - 점프(2026-11-27 요청: "Dock 끝에서 더 이동하려고 하면 게임처럼 점프하는 연출"): 턱 넘기처럼 포물선을 그린다. 높은 쪽 끝보다 18pt 위가 꼭대기이고, 올라갈 때 0.45초, 내려갈 때 0.4초다. 가로 이동은 Dock 윗면보다 높을 때만 해서 모서리를 넘는다(올라갈 때는 먼저 뛰어오르고, 내려갈 때는 먼저 넘어간 뒤 떨어진다). 점프하는 방향을 바라본다. 원작 그림자 같은 추가 그림은 넣지 않았다. 2026-11-28부터 뛰기 전 웅크리고, 가로 이동은 그 구간 안에서 부드러운 곡선으로 움직이며, 스프라이트가 눌리고 늘어난다([걷다가 점프하기](2026-11-28-walking-hop-and-screen-edges.md) 3번). 몸 가운데가 Dock 폭 안에 있는 펫(Dock이 생기거나 커져 뒤에 갇힌 펫)은 바로 올라간다.
   - 2026-11-27 수정: Dock을 아래로 옮길 때 바닥에 있던 펫이 Dock 뒤를 계속 걸었고, Dock이 앞에 있어 마우스로 잡을 수도 없었다(사용자 보고: "내려가니까 위로 못올리네"). 이어서 Dock 끝 Finder 아이콘 뒤를 걸었다(몸 가운데 기준이라 절반이 가려졌다). 바닥을 걷는 동안에도 0.25초마다 Dock을 다시 찾는다.
5. Dock 크기가 바뀌면 걷는 동안 0.25초 안에 새 크기를 반영한다(2026-11-27 요청: "긴 Dock에서 짧은 Dock으로 줄였을때도 펫이 알아서 Dock을 인식해 떨어지거나 해야해"). Dock 위의 펫은 화면 위치를 그대로 두고(창처럼 함께 옮겨지지 않는다), 몸 가운데가 새 Dock 끝 밖이면 바로 떨어진다. AI 활동이 없어 펫이 쉬는 동안에는 창 위와 같이 확인하지 않는다.
6. 펫이 떨어져 바닥에 닿는 순간 Dock과 겹치면 걷기 여부와 관계없이 정리한다. 몸 가운데가 Dock 안이면 Dock 위에 서고, 아니면 Dock 옆으로 비켜선다(2026-11-27 보고: 끌어 놓은 펫이 Dock 끝 Finder 아이콘 뒤에 남았다. 몸 일부가 Dock 끝 밖이라 착지하지 못했고, 쉬는 펫은 바닥에서 올라가지 않았다).
7. 펫 창은 Dock보다 앞(Dock 레벨 + 1), 게임 패널은 그보다 한 단계 앞(Dock 레벨 + 2)에 둔다. 둘 다 메뉴 막대보다 아래다(2026-11-27 요청: "Dock보다 앞에 나오도록 수정해줘. Dock뒤에 있으니까 조절이 안돼"). 펫과 패널은 Dock을 가릴 수 있다.
3. 위에서 떨어지는 펫은 Dock 위에 착지한다. Dock은 모든 창보다 앞에 있으므로, Dock에 가려진 창 윗변은 발판이 아니다.
4. Dock이 왼쪽·오른쪽에 있거나 자동 숨김이면 지금처럼 Dock을 뺀 영역의 바닥을 쓴다.

## Dock 폭 추정 (손쉬운 사용 권한 없음)

- `com.apple.dock` 설정에서 아이콘 크기(`tilesize`), 고정 앱(`persistent-apps`), 폴더·스택(`persistent-others`), 최근 앱 표시(`show-recents`, `recent-apps`)를 읽는다. 고정되지 않은 실행 중인 일반 앱을 더하고, Finder와 휴지통을 1개씩 더한다.
- 폭 = (타일 수 + 구분선 0.45타일 + 선반 여백 0.2타일) × 타일 간격. 타일 간격은 0.988 × `tilesize` + 2.42pt이고, 화면보다 길면 Dock처럼 간격을 줄인다. 높이(Dock 윗변)는 타일 간격 + 22pt다.
- 2026-11-27 손쉬운 사용 API와 화면 캡처로 잰 값에 맞췄다(타일 36개, 구분선 2개): 하단 `tilesize` 35 → 간격 37pt, 폭 1372pt / 하단 `tilesize` 19 → 간격 21.19pt, 폭 786pt, 윗변 43pt / 왼쪽 `tilesize` 66, 타일이 많아 27.3pt로 줄어든 1019pt.
- 화면의 사용 가능 영역은 Dock을 줄인 뒤에도 큰 Dock 기준(55pt)에 머물렀다. 그래서 높이는 계산값을 쓰고 사용 가능 영역은 상한으로만 쓴다.
- 같은 날 이 Mac에서 추정 폭은 실제보다 최소화 창 1개만큼 짧았다(`tilesize` 35: 1336/1372pt, 19: 765/786pt).
- 한계: 최소화한 창, 확대 효과, 최근 앱 개수 규칙은 반영하지 않아 몇 타일만큼 어긋날 수 있다. 간격·높이 식은 두 크기에서만 쟀다.

## Evidence

- `DockFoothold`(`FloatingPetPanel.swift`), `FloatingPetPanelTests.dockShelfWidthFollowsTilesAndShrinksToFit`, `aPetOnTheFloorUnderABottomDockClimbsOntoIt`(올라가기를 끄면 실패), `aPetBesideABottomDockNeverWalksBehindItAndClimbsAtItsSide`, `aPetOnABottomDockFallsWhenTheDockShrinksUnderIt`(크기 변경 처리를 끄면 실패), `anIdlePetDroppedOverTheDocksEndStandsOnIt`(착지 정리를 끄면 실패), `thePetSitsAboveTheDockAndBelowTheMenuBar`, `aDockJumpArcsOverTheCornerFromStartToEnd`, `aRoamingPetHopsBetweenTheFloorAndABottomDock`(내려가는 점프를 끄면 실패, 걸음마다 25pt 이하로만 움직임). 2026-11-28 "Dock 위로 점프해서 올라가는 것도 구현해줘": 앱에서는 바닥에서 올라가는 점프가 일어나지 않았다. 옆면에 닿았는지 직전 창 위치(`frame.minX`)로 판단했는데, 창 원점은 정수 pt로 맞춰지고 펫은 60fps에서 한 프레임에 0.5pt씩 움직여서, Dock 끝이 소수점이면 직전 위치가 이미 경계를 넘은 것으로 보였다. 걷기 상태의 x로 비교하도록 고쳤다(Dock 끝에서 내려가는 판단도 같다). `aPetOnTheFloorHopsOntoTheDockAtAppFrameRate`(60fps, 폭 786.4pt Dock, 양쪽 바닥에서 시작)가 고치기 전 600초 동안 한 번도 올라가지 못해 세 번 모두 실패했고, 고친 뒤 DesktopPetWindow 테스트 20개가 다섯 번 연속 통과했다. DesktopPetWindow 테스트 19개가 다섯 번 연속 통과, PetPresentation 665개 통과.
- 실제 앱: 2026-11-27 사용자 화면에서 첫 구현의 펫이 Dock 뒤(Chrome과 Arc 사이)에 있었다. 이어 Finder 아이콘 뒤에 있었다. 수정 뒤 Debug 앱을 다시 띄웠지만, 펫이 Dock이 없는 다른 모니터에서 시작해 Dock 위 걷기와 크기 변경은 아직 실제 앱에서 보지 못했다. 다시 띄운 Debug 앱의 펫 창은 레벨 21로 Dock(20)보다 앞이다.
