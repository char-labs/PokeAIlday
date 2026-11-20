# 야생 출현 레벨, 저장·설정 순서, 배틀 대기 진행 미터

Status: Implemented.
Approval: 2026-11-20 사용자 요청. 출현 레벨 범위를 올려 야생전 승리·포획 보상을 회복하고, 설정 화면의 버튼 배치를 맞춘다.
Current contracts: [로컬 모험](../domain/local-single-player.md)

## 야생 보상

- 야생전 승리와 포획 보상은 그대로 `max(50, 상대 레벨 × 20)`원이다. 공식은 처음부터 바뀐 적이 없고, 2026-11-10 [레벨 완화](../archive/specs/2026-11-10-wild-level-easing.md)로 평균 상대 레벨이 낮아져 보상이 줄었다. 아래 출현 레벨 조정으로 회복한다.

## 출현 레벨

- 새 야생 조우는 보유 포켓몬 레벨 중앙값 −2 ~ +1에서 고른다. 2~100으로 제한한 뒤 종별 최소 레벨을 적용한다. 이전 범위는 −4 ~ 0이었다.
- 이미 떠 있는 조우와 진행 중인 배틀의 포켓몬은 바꾸지 않는다.
- 평균 상대 레벨은 중앙값 −2에서 −0.5로 올라, 승리·포획당 평균 보상은 완화 전(중앙값 × 20)보다 약 10원 적다.

## 저장·설정 화면

- 로컬 저장·설정은 안내 → 알림 → 언어 → 업데이트 순서다. 업데이트는 맨 아래에서 "버전 x.y.z" 문구 아래 **업데이트 확인** 버튼을 둔다. 알림처럼 문구 위·버튼 아래로 버튼을 모두 왼쪽 끝에 맞춘다.
- 쓰이지 않는 온라인 계정 화면(`AccountPanel`)은 바꾸지 않는다.

## 배틀 대기 화면

- 대기 문구는 "다음 배틀을 기다리고 있어요", "AI 작업을 하면 야생 포켓몬을 만날 수 있어요."다(두 대기 화면 공통).
- 다음 조우까지의 진행(토큰·데스크톱 활동 합산, `TrainerGame.encounterProgress`)을 "야생 포켓몬의 기척" 칸 미터로 보여 준다. 20칸이 풀색으로 차례로 켜지고 숫자는 표시하지 않는다(보조 기술은 퍼센트로 읽는다). EXP 막대와 성격이 달라 EXP 모양을 쓰지 않는다. 배틀 화면형 대기에서는 상대 상태창 자리(y 40)에 둔다.
- 칸이 다 차도 직전 배틀 뒤 180초 간격이 남았으면 조우는 그 뒤에 나타난다.

## 게임 패널 크기 한도와 실행 시 초기화

- 가장자리·모서리 드래그 크기는 기존 확대 범위(0.8~2.4배) 안에서 모니터별로 다시 제한한다. 패널 높이는 사용 가능한 높이의 20% 이상, 가로·세로는 사용 가능한 영역의 90% 이하다(`PetDisplayPreferences.zoomLimits`). 14인치 MacBook Pro에서는 기존 범위 그대로이고, 큰 모니터에서는 최소가 올라가며, 작은 화면에서는 최대가 내려간다.
- 드래그 중 움직이는 가장자리는 화면의 사용 가능한 영역에서 멈춘다(`edgeResizeFrame`). 전에는 위치를 제한하지 않아 패널이 화면 밖으로 커질 수 있었다.
- 앱을 실행할 때마다 패널 확대·위치 기억을 지워 기본 크기·위치로 연다(`resetPanelForLaunch`). 실행 중에는 옮기거나 바꾼 크기를 계속 쓴다. 데스크톱 포켓몬 크기(⌘+/⌘−)는 따로 유지한다.

## 검증

- `CaptureFlowTests.wildVictoryAndCapturePayTwentyPerWildLevel`, `LocalWildLevelTests.newEncountersUseTheLowerMedianWindowAndKeepSpeciesFloors`(중앙값 20에서 18~21 관측): 레벨 범위 테스트는 구현 전 실패, 구현 후 통과. 보상 테스트는 기존 공식을 고정한다. PetDomain 427개 통과.
- `make ui-check` 통과(설정 렌더 `settings-language-*`).
- `GameSyncClientTests`의 `LocalGameRuntimeTests` 작업 감지 3건(`openAIDesktopMotionAndFinalXPRequireALocalTurn`, `dancesForCodexTurnWithoutUsageAndStopsOnCancellation`)은 변경 전 `c653ae4`에서도 같이 실패한다. 이번 변경과 무관하며 따로 확인이 필요하다.
