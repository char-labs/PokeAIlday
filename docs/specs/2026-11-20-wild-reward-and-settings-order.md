# 야생 출현 레벨 조정과 저장·설정 순서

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

## 검증

- `CaptureFlowTests.wildVictoryAndCapturePayTwentyPerWildLevel`, `LocalWildLevelTests.newEncountersUseTheLowerMedianWindowAndKeepSpeciesFloors`(중앙값 20에서 18~21 관측): 레벨 범위 테스트는 구현 전 실패, 구현 후 통과. 보상 테스트는 기존 공식을 고정한다. PetDomain 427개 통과.
- `make ui-check` 통과(설정 렌더 `settings-language-*`).
- `GameSyncClientTests`의 `LocalGameRuntimeTests` 작업 감지 3건(`openAIDesktopMotionAndFinalXPRequireALocalTurn`, `dancesForCodexTurnWithoutUsageAndStopsOnCancellation`)은 변경 전 `c653ae4`에서도 같이 실패한다. 이번 변경과 무관하며 따로 확인이 필요하다.
