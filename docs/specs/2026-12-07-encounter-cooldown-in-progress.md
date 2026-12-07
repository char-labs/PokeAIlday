# Change spec: 조우 간격을 진행률에 넣기

Status: Implemented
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
- Current contracts/tests/ADR/QA updated: [로컬 모험: 조우](../domain/local-single-player.md).
- Unresolved follow-ups: 없음.
