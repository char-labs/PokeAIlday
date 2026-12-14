# Change spec: 창 가장자리에서 포물선으로 점프해 내려가기

Status: Implemented
Owner: 사용자
Approval: 2026-12-14 사용자 요청("창 위에 미니 펫을 놓으면 떨어질 수도 있어야 하고, 떨어질 때는 점프해서 떨어지는 걸로 해줘. 떨어질때 포물선 그리면서") 뒤 "AI 작업 시 돌아다니다가 창위에서 영역을 넘어 떨어질때 점프", "모든 펫" 선택
Current contract: [macOS 조작](../guides/macos-controls.md)
Related plan: 없음

## Change and acceptance

AI 작업 중 창 위를 걷던 펫이 창 가장자리를 넘어 떨어질 때, 수직으로 떨어지지 않고 걷던 방향으로 점프해 포물선을 그리며 내려간다.

1. 일반 펫과 미니 펫 모두 같다.
2. 웅크림(`DockJump.crouch`) 뒤 Dock 점프와 같은 60° 각도로 뛰어 가장자리보다 18pt 높이 오른다.
3. 공중에서도 바깥쪽으로 같은 속도로 움직이고, 처음 닿는 창·Dock·화면 바닥에 착지한 뒤 다시 걷는다. 화면 좌우 끝에서는 옆으로 더 가지 않는다.
4. 점프할 때 스프라이트가 걷기 점프와 같이 눌렸다 늘어난다.

바꾸지 않는 것: 언제 떨어지는지(AI 작업 중 가장자리에서 5번 중 2번꼴), 고정을 풀거나 드래그해 놓았을 때의 수직 낙하, Dock에서 바닥으로 내려가는 점프.

## Constraints and open decisions

- 바깥으로 가는 만큼 착지 위치가 멀어진다(150pt 낙차에서 가장자리 밖 약 85pt). 바로 아래 창이 좁으면 그 창을 넘어 더 아래로 내려갈 수 있다.

## Evidence and completion

- Targeted checks and acceptance evidence: `FloatingPetPanelTests.walkingOffAWindowEdgeLeapsAlongAnArc`(일반·미니 몸 크기, 가장자리보다 10pt 이상 오르는지, 계속 바깥으로 가는지, 아래 창에 착지하는지). 수정 전 실패, 수정 후 통과. `roamingTurnsOrWalksOffTheWindowEdge`는 아래 창을 820pt로 넓혀 착지를 그대로 확인한다. `DesktopPetWindow` 32개, `make ui-check` 통과.
- Verification scope/date and skipped checks: 2026-12-14 macOS 14.8.7 VM Debug 앱 실기, 미니 펫. TextEdit 창(450×220pt) 위에 펫을 끌어 놓고 가짜 Claude 턴으로 AI 작업 상태를 만든 뒤 펫 창 위치를 기록했다. 창 오른쪽 끝에서 웅크린 뒤 약 15pt 솟아오르고, 계속 오른쪽으로 가며 떨어져 이륙 지점에서 약 92pt 바깥의 Dock에 착지한 뒤 다시 걸었다(창 위에서 Dock까지 약 280pt 낙차). 같은 날 일반 펫(`2cdc570e`)도 같은 장면에서 약 15pt 솟아오른 뒤 이륙 지점에서 약 91pt 바깥의 Dock에 착지했다. macOS 15 이상의 실기는 하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: [macOS 조작](../guides/macos-controls.md) 창 가장자리 단락.
- Unresolved follow-ups and their active destination: 없음.
