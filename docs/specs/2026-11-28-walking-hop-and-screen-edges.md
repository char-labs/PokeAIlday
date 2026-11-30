# Change spec: 걷다가 점프하기와 화면 가장자리 잘림

Status: Implemented — 2026-11-28 사용자 요청("포켓몬이 AI 작업중 돌아다니는데, 가끔씩 점프하는 것도 구현해줘. 이전에 Dock에 걸리면 점프하는 것도 구현했는데, 그와 맞춰서 진행", "포켓몬이 화면에서 가끔 짤리는 현상이 있던데 잘리지 않도록 수정해줘"). 같은 날 선택: 바닥·창 위·Dock 위 어디서든 8~20초마다 점프, 잘린 곳은 몸통 좌우와 머리 위쪽. 추가 요청: "제자리 점프가 아니라 이동하면서 점프로 포물선을 그리듯이".
Owner: char-yb
Current contracts: [macOS 조작](../guides/macos-controls.md#창-위치와-크기), [하단 Dock 위 걷기](2026-11-27-bottom-dock-foothold.md), [창 위 걷기](2026-11-22-desktop-pet-walking.md)

## 변경과 수용 기준

1. AI 활동 중 걷는 펫은 바닥·창 위·Dock 위에서 8~20초에 한 번 무작위로 점프한다. 포물선 모양과 시간은 Dock 점프와 같고(0.4초), 꼭대기는 28pt다(처음 18pt, 같은 날 "점프 높이를 좀 더 높여봐"로 높였다. Dock 오르내리기 점프는 18pt 그대로). 점프하는 동안 걷던 방향으로 걷기 속도의 3배(36pt)를 나아가며 포물선을 그린다. 지금 가는 걸음에 36pt 이상 남았을 때만 뛰어서 공중에서 방향을 바꾸지 않는다. 점프 중 Dock 옆면·Dock 끝·창 모서리에 닿으면 지금처럼 Dock 점프나 떨어지기로 이어진다. 창 위에서는 머리가 메뉴 막대 아래에 남도록 높이를 줄인다.
2. 걷는 동안 스프라이트가 위로 튀고(6pt, 작은 펫은 3pt) 좌우로 4° 기울어지는 춤까지 화면 안에 들어오게 걷기 범위를 잡는다. 이전에는 서 있는 몸통 경계만 화면 안으로 묶어서, 화면 좌우 끝과 메뉴 막대 바로 아래에서 몸통과 머리가 몇 pt씩 화면 밖으로 나갔다.
3. 자연스러운 점프(같은 날 요청: "점프할때 자연스러운 점프로 변경해줘. 지금 너무 경직되서 점프하고있어"). 걷다가 하는 점프와 Dock 오르내리기 점프 모두 뛰기 전 0.08초 웅크린다. 스프라이트는 발끝을 기준으로 웅크릴 때 높이 0.82배로 눌리고, 뛰어오를 때 1.12배로 늘어나고, 꼭대기에서 원래 모양이 되고, 착지 직후 0.86배로 눌렸다가 0.12초 뒤 돌아온다. 폭은 높이의 역수 제곱근이다. 점프하는 동안 걷기 춤(튀기·기울이기)은 멈춘다. 걷다가 하는 점프의 가로 속도는 3배로 튀지 않고, 웅크릴 때 잠깐 느려졌다가 공중에서 사인 곡선으로 빨라지고(꼭대기 π+1배, 평균 3배) 착지할 때 걷기 속도로 돌아온다. Dock 점프의 가로 이동은 모서리를 넘는 구간 안에서 시작과 끝 속도가 0인 곡선(smootherstep)으로 바꿔, 수직→수평→수직으로 꺾이던 경로가 부드러운 곡선이 됐다. Dock 끝에서 내려가는 점프는 2026-11-27부터 있었다([하단 Dock 위 걷기](2026-11-27-bottom-dock-foothold.md) 2번). 동작 줄이기 설정에서는 모양 변화를 하지 않는다.
4. Dock 점프 거리(같은 날 요청: "Dock으로 펫 점프 시 조금 거리를 두고 점프해서 Dock 위로 가게끔 해줘. 마찬가지로 Dock에서 내려갈때도 Dock과 너무 가깝지 않게 착지하도록"). 바닥에서 Dock으로 오를 때 몸통이 Dock 옆면에서 20pt 떨어진 곳에서 뛰고, Dock 끝에서 12pt 안쪽에 착지한다. 내려갈 때도 Dock 옆면에서 20pt 떨어진 바닥에 착지한다. 이전에는 옆면에 닿아서 뛰고, 끝에서 4pt 안쪽·바깥쪽에 착지했다.
6. Dock 점프 각도(같은 날 요청: "Dock으로 점프 시 각도가 약간 90도 느낌인데, 60도 각도로 점프하게 해줘. 내려가는 것도 포함"). 이전에는 Dock 높이까지 수직으로 오른 뒤에야 옆으로 움직였다. 이제 공중에 있는 내내 같은 속도로 옆으로 움직이고, 오르내릴 때 모두 60°로 뛴다. 60° 포물선은 이동 거리의 약 30%를 간 뒤에야 Dock 높이에 닿으므로, 오를 때는 몸통이 Dock 모서리에 걸리지 않도록 옆면에서 그만큼(28pt 몸통 기준 약 33pt, 최소 20pt) 떨어져서 뛴다. 작은 펫은 Dock 끝에서 약 47pt 안쪽에 착지한다. 내려갈 때는 몸통 전체가 모서리를 지난 뒤 Dock 높이 아래로 내려가고, 옆면에서 20pt 넘게(28pt 몸통 기준 약 31pt) 떨어진 바닥에 착지한다.
5. 전체화면과 Space 전환(같은 날 보고: 전체화면 앱에서 펫이 없는 Dock 높이에 떠 있었다). 다른 앱 창이 메뉴 막대까지 화면 전체를 덮으면 전체화면 Space로 보고, Dock 발판을 없애 화면 바닥을 걷게 한다. 전체화면에서도 `NSScreen.visibleFrame`은 Dock 높이를 그대로 빼고 알려 주기 때문이다. Space가 바뀌면 그 Space의 창과 Dock을 다시 읽고, Dock이 펫 밑에 있으면 Dock 위에 서고 아니면 그 자리에서 떨어져 아래 창이나 바닥에 선다.

Non-goals: 원작 그림자·착지 효과음, 끌어서 화면 밖에 걸쳐 놓은 펫 되돌리기(사용자가 놓은 위치를 유지한다).

## Evidence

- 점프: `FloatingPetPanel.hopPace`·`hopLift`가 `DockJump`(평지, 28pt·0.4초)를 재사용한다. 바닥과 창·Dock 위 걷기 모두 같은 경로를 쓴다. `FloatingPetPanelTests.aWalkingPetHopsForwardAlongTheDockHopsArc`(60fps, 30초 동안 점프 5번 이상, 꼭대기 26~30.5pt(18pt 시절 16~20.5pt), 공중에서 25pt 넘게 이동)가 통과했다. 점프 없이는 공중 구간이 없어 실패한다.
- 잘림: `DesktopPetLayout.walkingBounds`가 위로 튀는 높이(`bounce`)와 기울기(`tilt`, 표면 가운데 기준 회전) 여유를 더한다. 발 위치는 그대로다. `PetDisplayPreferencesTests.walkingBoundsHoldTheDancingSprite`가 고치기 전 좌우와 위 모두 실패했고 고친 뒤 통과했다.
- 2026-11-28: DesktopPetWindow 21개가 다섯 번 연속 통과했다. PetPresentation 666개 중 `HGSSVisualAuditTests.moveReceiptCoversAnAlreadyOpenPartyMenu` 1개만 가끔 실패한다. 픽스처 포켓몬의 성별이 무작위라 성별 기호 픽셀이 달라지는 기존 문제이고, 다시 돌리면 통과한다. `make ui-check`도 통과했다.
- Dock 점프 거리: `FloatingPetPanel.dockJumpGap`(20pt)·`dockLandingInset`(12pt). `FloatingPetPanelTests.dockJumpsKeepTheirDistanceFromTheDocksSide`(60fps로 오르기·내려가기를 한 번씩 보고 뛰는 곳과 착지 위치를 잰다).
- Dock 점프 각도: `DockJump.takeOffAngle`(60°)·`run(from:to:)`·`clearance(from:to:)`, `FloatingPetPanel.dockClimb`. `FloatingPetPanelTests.aDockJumpTakesOffAtSixtyDegrees`(오르기·내리기 모두 뛰는 순간 각도 60±1°, 공중에서 옆 속도 일정). 모서리를 지나는 동안 Dock과 겹치지 않는 것은 `aRoamingPetHopsBetweenTheFloorAndABottomDock`가 확인한다. 처음 고친 판(20pt에서 뛰기)은 이 테스트에서 모서리와 1pt 겹쳐 실패했다.
- 전체화면·Space: `DockFoothold.isFullScreenSpace(on:)`(CGWindowList의 층 0 창 경계만 읽는다), `FloatingPetPanel.spaceDidChange()`(`NSWorkspace.activeSpaceDidChangeNotification`). `FloatingPetPanelTests.switchingToAFullScreenSpaceDropsThePetOffTheDockAndBackOnIt`. 2026-11-28 DesktopPetWindow 27개 통과. 실제 앱에서 전체화면 전환은 아직 확인하지 않았다.
- 실제 앱(Debug, 격리 홈, 설치본과 동시 실행, 2026-11-28): AI 작업 중 펫 창 위치를 33ms마다 40초 동안 읽었다. 점프 3번, 꼭대기 18~19pt, 공중에서 31~33pt 이동. 화면 가장자리·메뉴 막대 근처 잘림은 눈으로 아직 보지 못했다.
- 자연스러운 점프: `DockJump.crouch`·`total`, `FloatingPetPanel.hopPace(at:)`, `onJump` → 앱 → `PetView.jump`, `PetJump.scale(at:)`(`DesktopPetLayout.swift`)·`footAnchor`. 새 테스트 `FloatingPetPanelTests.aDockJumpCrouchesAndMovesSidewaysWithoutJerks`(가로 이동을 예전처럼 직선으로 되돌리면 실패), `aWalkingHopSpeedsUpAndSlowsDownSmoothly`, `PetDisplayPreferencesTests.aJumpSquashesAndStretchesTheSprite`. `make ui-check` 통과(PetPresentation 116, DesktopPetWindow 25, TokenUsageTracking 73). 실제 앱(Debug, 2026-11-28): 펫 창을 45초 동안 603장 캡처해 점프 4번을 잡았다. 그림 높이·폭이 평소 104~105·110, 웅크림 87~90·119~123, 뛰어오를 때 110~116·105~109, 착지 직후 92~97·115~119였고, 발끝 위치는 모든 프레임에서 같았다. 같은 날 Dock 위에 둔 펫이 3분 동안 Dock 끝에서 바닥으로 두 번 점프해 내려가고 한 번 올라가는 것도 봤다.
- 2026-11-30 화면 모서리 떨림 제보. 격리한 Debug 앱에서 알통몬을 외장 화면 왼쪽 위에 놓자 가로 위치가 그대로인 채 낙하 중 135pt 위로 되돌아갔다. 창 이동 알림에서 AppKit의 화면 위치 보정이 펫의 낙하와 번갈아 실행되는 것을 확인했다. 별도로 화면 경계에 걸친 투명 창 때문에 이웃 화면 바닥에 착지하는 경우도 재현했다(예상보다 213pt 아래).
- 수정 후 펫 몸통 중심으로 화면을 선택하고, 투명 여백이 화면 밖으로 걸친 동안에는 현재 화면 배치에서 앱이 지정한 창 위치를 유지한다. 격리 Debug 앱에 드래그·버튼 해제 이벤트를 보내 내장 2배율 화면과 외장 1배율 화면 두 대의 네 모서리에서 알통몬의 창 좌표를 약 33ms 간격으로 읽었다. 12곳 모두 잡고 있는 동안 이동량과 손을 놓은 뒤 위로 되튀는 양이 0pt였다. 이상해씨도 내장 화면 오른쪽 위와 같은 외장 화면 왼쪽 위에서 바닥까지 되튀지 않고 착지했다. 제보자 Mac의 화면 구성은 미확인이다.
- 회귀 테스트 `droppingAtEitherBottomCornerKeepsThePetOnItsDisplay`는 두 몸통 크기로 드래그 유지, 지연된 창 위치 보정, 낙하, 바닥 착지, 걷기 재개를 확인한다. DesktopPetWindow 테스트 29개가 두 번 연속 통과했다.
