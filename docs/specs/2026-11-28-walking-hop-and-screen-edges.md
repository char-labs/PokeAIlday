# Change spec: 걷다가 점프하기와 화면 가장자리 잘림

Status: Implemented — 2026-11-28 사용자 요청("포켓몬이 AI 작업중 돌아다니는데, 가끔씩 점프하는 것도 구현해줘. 이전에 Dock에 걸리면 점프하는 것도 구현했는데, 그와 맞춰서 진행", "포켓몬이 화면에서 가끔 짤리는 현상이 있던데 잘리지 않도록 수정해줘"). 같은 날 선택: 바닥·창 위·Dock 위 어디서든 8~20초마다 점프, 잘린 곳은 몸통 좌우와 머리 위쪽. 추가 요청: "제자리 점프가 아니라 이동하면서 점프로 포물선을 그리듯이".
Owner: char-yb
Current contracts: [macOS 조작](../guides/macos-controls.md#창-위치와-크기), [하단 Dock 위 걷기](2026-11-27-bottom-dock-foothold.md), [창 위 걷기](2026-11-22-desktop-pet-walking.md)

## 변경과 수용 기준

1. AI 활동 중 걷는 펫은 바닥·창 위·Dock 위에서 8~20초에 한 번 무작위로 점프한다. 포물선 모양과 시간은 Dock 점프와 같고(0.4초), 꼭대기는 28pt다(처음 18pt, 같은 날 "점프 높이를 좀 더 높여봐"로 높였다. Dock 오르내리기 점프는 18pt 그대로). 점프하는 동안 걷던 방향으로 걷기 속도의 3배(36pt)를 나아가며 포물선을 그린다. 지금 가는 걸음에 36pt 이상 남았을 때만 뛰어서 공중에서 방향을 바꾸지 않는다. 점프 중 Dock 옆면·Dock 끝·창 모서리에 닿으면 지금처럼 Dock 점프나 떨어지기로 이어진다. 창 위에서는 머리가 메뉴 막대 아래에 남도록 높이를 줄인다.
2. 걷는 동안 스프라이트가 위로 튀고(6pt, 작은 펫은 3pt) 좌우로 4° 기울어지는 춤까지 화면 안에 들어오게 걷기 범위를 잡는다. 이전에는 서 있는 몸통 경계만 화면 안으로 묶어서, 화면 좌우 끝과 메뉴 막대 바로 아래에서 몸통과 머리가 몇 pt씩 화면 밖으로 나갔다.
3. 자연스러운 점프(같은 날 요청: "점프할때 자연스러운 점프로 변경해줘. 지금 너무 경직되서 점프하고있어"). 걷다가 하는 점프와 Dock 오르내리기 점프 모두 뛰기 전 0.08초 웅크린다. 스프라이트는 발끝을 기준으로 웅크릴 때 높이 0.82배로 눌리고, 뛰어오를 때 1.12배로 늘어나고, 꼭대기에서 원래 모양이 되고, 착지 직후 0.86배로 눌렸다가 0.12초 뒤 돌아온다. 폭은 높이의 역수 제곱근이다. 점프하는 동안 걷기 춤(튀기·기울이기)은 멈춘다. 걷다가 하는 점프의 가로 속도는 3배로 튀지 않고, 웅크릴 때 잠깐 느려졌다가 공중에서 사인 곡선으로 빨라지고(꼭대기 π+1배, 평균 3배) 착지할 때 걷기 속도로 돌아온다. Dock 점프의 가로 이동은 모서리를 넘는 구간 안에서 시작과 끝 속도가 0인 곡선(smootherstep)으로 바꿔, 수직→수평→수직으로 꺾이던 경로가 부드러운 곡선이 됐다. Dock 끝에서 내려가는 점프는 2026-11-27부터 있었다([하단 Dock 위 걷기](2026-11-27-bottom-dock-foothold.md) 2번). 동작 줄이기 설정에서는 모양 변화를 하지 않는다.

Non-goals: 원작 그림자·착지 효과음, 끌어서 화면 밖에 걸쳐 놓은 펫 되돌리기(사용자가 놓은 위치를 유지한다).

## Evidence

- 점프: `FloatingPetPanel.hopPace`·`hopLift`가 `DockJump`(평지, 28pt·0.4초)를 재사용한다. 바닥과 창·Dock 위 걷기 모두 같은 경로를 쓴다. `FloatingPetPanelTests.aWalkingPetHopsForwardAlongTheDockHopsArc`(60fps, 30초 동안 점프 5번 이상, 꼭대기 26~30.5pt(18pt 시절 16~20.5pt), 공중에서 25pt 넘게 이동)가 통과했다. 점프 없이는 공중 구간이 없어 실패한다.
- 잘림: `DesktopPetLayout.walkingBounds`가 위로 튀는 높이(`bounce`)와 기울기(`tilt`, 표면 가운데 기준 회전) 여유를 더한다. 발 위치는 그대로다. `PetDisplayPreferencesTests.walkingBoundsHoldTheDancingSprite`가 고치기 전 좌우와 위 모두 실패했고 고친 뒤 통과했다.
- 2026-11-28: DesktopPetWindow 21개가 다섯 번 연속 통과했다. PetPresentation 666개 중 `HGSSVisualAuditTests.moveReceiptCoversAnAlreadyOpenPartyMenu` 1개만 가끔 실패한다. 픽스처 포켓몬의 성별이 무작위라 성별 기호 픽셀이 달라지는 기존 문제이고, 다시 돌리면 통과한다. `make ui-check`도 통과했다.
- 실제 앱(Debug, 격리 홈, 설치본과 동시 실행, 2026-11-28): AI 작업 중 펫 창 위치를 33ms마다 40초 동안 읽었다. 점프 3번, 꼭대기 18~19pt, 공중에서 31~33pt 이동. 화면 가장자리·메뉴 막대 근처 잘림은 눈으로 아직 보지 못했다.
- 자연스러운 점프: `DockJump.crouch`·`total`, `FloatingPetPanel.hopPace(at:)`, `onJump` → 앱 → `PetView.jump`, `PetJump.scale(at:)`(`DesktopPetLayout.swift`)·`footAnchor`. 새 테스트 `FloatingPetPanelTests.aDockJumpCrouchesAndMovesSidewaysWithoutJerks`(가로 이동을 예전처럼 직선으로 되돌리면 실패), `aWalkingHopSpeedsUpAndSlowsDownSmoothly`, `PetDisplayPreferencesTests.aJumpSquashesAndStretchesTheSprite`. `make ui-check` 통과(PetPresentation 116, DesktopPetWindow 25, TokenUsageTracking 73). 실제 앱(Debug, 2026-11-28): 펫 창을 45초 동안 603장 캡처해 점프 4번을 잡았다. 그림 높이·폭이 평소 104~105·110, 웅크림 87~90·119~123, 뛰어오를 때 110~116·105~109, 착지 직후 92~97·115~119였고, 발끝 위치는 모든 프레임에서 같았다. 같은 날 Dock 위에 둔 펫이 3분 동안 Dock 끝에서 바닥으로 두 번 점프해 내려가고 한 번 올라가는 것도 봤다.
