# Change spec: 야생 출현 토큰 기준 상향

Status: Verified
Owner: char-yb
Approval: 2026-11-13 사용자 요청("금방 야생 포켓몬이 출현한다")과 기준값 선택(10,000토큰)
Current contract: [현재 로컬 모험](../domain/local-single-player.md) · [활동 기반 조우 v6](../domain/battle/hgss-probability-policy.md#활동-기반-조우-v6)

## Change and acceptance

로컬 모험의 야생 출현 진행률을 CLI 유효 토큰 2,500(25 credit)에서 10,000(100 credit)으로 올린다. 근거: 이 Mac의 최근 7일 Claude Code 기록에서 작업 시간당 유효 토큰 중앙값이 약 34,000이라 기존 기준은 시간당 약 13회 출현했다. 새 기준은 같은 사용량에서 시간당 약 3회다.

- 9,999토큰에서는 출현하지 않고 10,000토큰에서 출현한다.
- 조우 종료 후 180초 간격, 진행률 보존, 조우·전투·포획 정리 중 미적립은 그대로다.
- Desktop 인정 활동은 계속 180초에 한 번 채운다(토큰 기준만 변경).
- 특성 보정(Illuminate 2배, Stench 절반)은 같은 비율로 유지한다. 한 번의 사용량 반영 상한은 기준의 2배(200 credit)로 비율을 유지한다.

Non-goals: 온라인(서버 카탈로그) 기준 75, 출현 풀·전설 보장·보상은 바꾸지 않는다.

## Constraints and open decisions

기존 저장의 진행률은 그대로 이어지며, 저장 복원 시 상한은 100으로 늘어난다. 온라인 경로는 다음 토큰 반영에서 75로 다시 제한된다.

## Evidence and completion

- `LocalSinglePlayerTests.encounterThresholdCooldownAndNoDuplicateGrowth`(9,999/10,000 경계와 180초 간격), `mixedActivityUsesOneSharedEncounterGauge`(토큰 40% + Desktop 108초), `LocalAbilityLifecycleTests`(5,200토큰에서 Illuminate만 출현).
- 2026-11-13 PetDomain 345개 통과.
