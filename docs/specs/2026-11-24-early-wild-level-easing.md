# Change spec: 초기 사용자의 야생 출현 레벨 완화

Status: Implemented
Owner: char-yb
Approval: 2026-11-24 사용자 요청 — 초기 사용자를 위해, 파티와 박스에 Lv.25 이상인 포켓몬이 하나도 없으면 야생 출현 레벨 범위 전체를 1 낮춘다.
Current contracts: [로컬 모험](../domain/local-single-player.md), [관동 관장과 야생 출현](../domain/battle/kanto-gyms-and-encounters.md)

## Change and acceptance

1. 파티나 PC 박스에 Lv.25 이상인 포켓몬이 한 마리라도 있으면 새 야생 조우는 기존대로 파티 레벨 중앙값 −2 ~ +1에서 고른다([2026-11-20 명세](2026-11-20-wild-reward-and-settings-order.md)).
2. 한 마리도 없으면 범위의 양 끝을 1씩 낮춰 중앙값 −3 ~ 0에서 고른다.
3. 2~100 제한과 종별 최소 레벨은 그대로 뒤에 적용한다. 이미 떠 있는 조우와 진행 중인 배틀은 바꾸지 않는다.

Non-goals: 출현 종·희귀도, 보상 공식(`max(50, 상대 레벨 × 20)`), 서버 경로.

## Constraints and open decisions

- 완화 대상의 야생전 승리·포획 보상은 평균 20원 줄어든다(최소 ¥50은 유지).
- Lv.25 판정은 박스를 포함하지만 중앙값은 기존대로 파티만으로 계산한다.
- 중앙값이 4 이하이면 하한 2 때문에 실제 범위가 더 좁다(예: 중앙값 3 → Lv.2만).

## Evidence and completion

- Targeted checks: `LocalWildLevelTests`(Lv.25 미만 범위 17~20, 파티에 Lv.25 이상이 있을 때 18~21, 박스의 Lv.25가 기존 범위를 유지).
- Unresolved follow-ups: 실제 앱에서의 확인.
