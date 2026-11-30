# Change spec: 라운지 러닝슈즈와 손님 걸음 속도

Status: Implementing
Owner: char-yb
Approval: 2026-11-30 사용자 요청("NPC 너무 움직여. 움직이는 횟수의 주기가 너무 빠른 거 같아", "스페이스바나 shift를 누르고 방향키 조작 시 러닝슈즈 모드가 되도록 원작 하트골드처럼 재현 및 구현해줘")
Current contract: [macOS 조작](../guides/macos-controls.md#라운지)
Related: [라운지 1차](2026-11-30-lounge-v1.md), [안내 NPC](2026-11-30-lounge-guide-npcs.md)

## Change and acceptance

### 손님 걸음 속도(승인된 동작 복원)

- 손님은 원작 MV_RND처럼 16·32·48·64프레임 기다리고, 8프레임에 한 칸 걷는다. 이 수는 원작 필드의 30Hz 프레임이다.
- 라운지는 60Hz로 한 프레임씩 진행한다. 그런데 손님만 이 수를 그대로 써서 원작보다 두 배 자주, 두 배 빠르게 움직였다. 주인공은 이미 60Hz 기준(16프레임)이었다.
- 손님의 대기와 걸음을 60Hz로 바꾼다. 대기는 32·64·96·128프레임, 한 걸음은 16프레임이다.

### 러닝슈즈

- 원작처럼 달리기 버튼을 누른 채 방향키로 걸으면 달린다. 원작의 B 버튼 자리에 Space와 Shift를 쓴다.
- 달리기 한 걸음은 원작 대시 명령(`MapObjectMovementCmd088…091`: 30Hz 4프레임, 프레임당 4유닛, 애니메이션 9)을 따른다. 라운지 60Hz로는 8프레임이고, 걷기(`Cmd012…015`: 30Hz 8프레임, 프레임당 2유닛)의 두 배 빠르기다.
- 달리는 동안에는 주인공 그림의 달리기 줄(시트 5–8행, 원작 HERO·HEROINE 텍스처 17–32번)을 쓴다. 멈추면 걷기 서 있는 그림으로 돌아온다.
- 한 걸음을 시작할 때 달리기 키를 보고, 걷는 도중에 키를 바꾸면 다음 걸음부터 바뀐다.
- 필드에서 Space는 달리기 키다. 원작 B처럼 말을 걸지 않고, 말 걸기는 Enter로만 한다. 대화창에서는 지금처럼 Space로도 넘긴다.
- 클릭으로 걸어가는 길은 걷는다.

Non-goals: 러닝슈즈 받기 이벤트(처음부터 신고 있다), 달리기 효과음, 자전거.

## Constraints and open decisions

- 달리기 애니메이션 9의 프레임 순서는 확인하지 않았다. 걷기와 같은 규칙(걸음 앞 절반에 왼발·오른발 그림을 번갈아)을 쓴다.
- 원작은 30Hz 필드라고 가정한다(주인공 16프레임과 같은 가정, [라운지 1차](2026-11-30-lounge-v1.md)의 미확인 목록).

## Evidence and completion

- 손님 속도: `LoungeWanderer`의 대기와 걸음을 60Hz로 바꿨다. `guidesWanderWithinOneTileOfTheirStartLikeHGSS`의 기준값을 60Hz로 바꿨고 통과했다(수정 전 실패는 따로 돌려 보지 않았다).
- 러닝슈즈: `LoungeWalker`가 걸음을 시작할 때 달리기 키를 읽어 8프레임 대시와 달리기 줄(`frameRow`)을 쓴다. Shift+방향키는 방향키로 읽는다(`GameKey.decode`). 필드의 Space는 말을 걸지 않는다(`GameKeyboardRouter.keyCode`). 테스트 `theRunKeyDashesATileInEightFramesOnTheRunningRows`, `shiftWithAnArrowDecodesToTheArrow`, `spaceDoesNotTalkInTheField`(막는 줄을 뺀 상태에서 실패 확인)가 통과했다. 실제 키보드의 Shift·Space 상태 읽기는 테스트로 재현하지 못한다.
- 실제 앱 확인:
