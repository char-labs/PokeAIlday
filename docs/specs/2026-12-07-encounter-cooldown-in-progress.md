# Change spec: 조우 간격을 진행률에 넣기

Status: Verified (2026-12-08 실제 앱 확인. 조우 알림 전달은 테스트 근거로 사용자 승인)
Owner: char-yb
Approval: 2026-12-07 사용자 요청. 대기 화면이 100%인데 몬스터가 한참 뒤에야 나와 "100%가 완전 100%가 아닌가"라고 물었고, 원인(조우 종료 뒤 180초 간격)을 들은 뒤 "타이머도 퍼센테이지 수치에 포함되어 바로 100%가 되면 조우되도록 해줘"라고 요청했다.
Current contract: [로컬 모험: 조우](../domain/local-single-player.md)

## Change and acceptance

이전에는 대기 화면 진행률이 쌓인 진행(토큰·데스크톱 활동)만 보여 줬다. 직전 조우가 끝나고 180초가 지나기 전에 진행이 다 차면 100%로 보였지만 조우가 생기지 않았다. 180초가 지난 뒤에도 다음 저장(새 토큰이나 데스크톱 활동 묶음)이 있어야 조우가 생겼다.

1. 보이는 진행률은 `min(쌓인 진행, 직전 조우 종료 뒤 경과 ÷ 180초)`이다(`TrainerGame.encounterProgress(observedDesktopSeconds:now:)`). 직전 조우가 없으면 쌓인 진행 그대로다.
2. 간격이 더 느리면 진행률이 시간에 따라 오른다. 앱은 간격이 끝날 때까지만 시계(`TokenUsageStore.encounterClock`)를 움직여 화면을 다시 그린다.
3. 진행이 다 찼고 보이는 진행률이 100%가 되면 다음 활동 확인 주기(약 0.35초) 안에 조우를 만들고 저장한 뒤 조우 알림을 보낸다. 토큰이나 데스크톱 활동이 없어도 생긴다.
4. 들판·기존 대기 화면 모두 같은 값을 쓴다.

Non-goals:
- 180초 간격과 400 credit·300초 기준은 바꾸지 않는다.
- 온라인 세션의 간격(`OnlineGameSession`, 서버 정책)은 바꾸지 않는다.

## Constraints and open decisions

- 원작에 없는 앱의 선택이다. 간격 자체가 앱의 규칙이다.
- 세이브 형식은 그대로다. 간격은 이미 저장된 `lastResolvedAt`에서 계산한다.
- 쌓인 진행을 보여 주는 부분(잎 날림, 수풀 거리)은 이 값을 따른다. 간격 때문에 오르는 동안에도 잎이 날 수 있다.

## Evidence and completion

- Targeted checks and acceptance evidence: `PetDomainTests/EncounterGaugeTests.shownProgressWaitsForTheCooldownAndReachesOneOnlyWhenTheEncounterCanAppear`, `GameSyncClientTests/LocalNotificationRuntimeTests.fullGaugeWaitsOnTheShownCooldownAndTheEncounterAppearsTheTickItReachesOneHundredPercent` (2026-12-07 통과). 같은 실행에서 `EncounterGaugeTests`·`TrainerGameTests`·`LocalSinglePlayerTests`·`LocalGameRuntimeTests`·`LocalNotificationRuntimeTests` 전부 통과.
- Verification scope/date and skipped checks: 2026-12-07 단위 테스트만. 실제 앱에서 배틀 뒤 3분을 기다려 보는 확인은 하지 않았다. 수정을 뺀 상태에서 새 테스트가 실패하는지는 따로 돌리지 않았다.
- 2026-12-08 실제 앱 확인(Debug 0.3.8 build 45, 격리 홈, 백그라운드 조작): 조우 게이지를 가득 채우고(`encounterXP` 400) 직전 조우 종료(`lastResolvedAt`)만 과거로 옮긴 세이브로 확인했다. 토큰 기록은 연결하지 않았다.
  - 들판: 종료 뒤 46초에 연 대기 화면이 25%였고, 약 1.7초마다 1%씩 올랐다(180초 ÷ 100). 계산한 시각에 100%가 됐고, 0.9초 뒤 기록에서 "풀숲에서 야생 포켓몬이 나타났어요!"와 배틀하기·나중에가 보였다. 앞선 두 번의 시도에서도 간격이 끝난 뒤 조우가 생겨 있었다.
  - 기존(0.3.2) 화면: 설정에서 기존으로 바꾼 뒤 종료 132초 지점의 풀숲 막대가 73%(124px 중 90px, 계산값 73%)였다. 간격이 끝난 뒤 1.5초 안에 "야생 포켓몬이 나타났어요!"와 예/아니요가 떴다.
  - 보지 못한 것: 조우 시스템 알림이 실제로 전달됐는지는 보지 않았다. 패널을 연 채로 확인했고, 알림 센터와 시스템 로그에서 확인할 기록을 찾지 못했다. 알림을 보내는 코드 경로는 위 `LocalNotificationRuntimeTests`가 검사한다.
- Current contracts/tests/ADR/QA updated: [로컬 모험: 조우](../domain/local-single-player.md).
- Unresolved follow-ups: 없음.
