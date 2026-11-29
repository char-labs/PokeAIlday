# Change spec: 레벨 범위를 넘는 종은 야생 후보에서 뺀다

Status: Implemented
Owner: 사용자
Approval: 2026-11-29 사용자 결정 — 파티 중앙값 31 근처에서 코뿌리(최소 Lv.42)가 Lv.42로 나왔다. "범위보다 높은 종은 후보에서 빼줘." 전설·환상에도 적용하고, 뮤의 최소 출현 레벨은 70으로 한다.
Current contract: [로컬 야생 레벨](../domain/local-single-player.md), [로컬 전설·환상 포켓몬](../domain/battle/kanto-gyms-and-encounters.md#로컬-전설환상-포켓몬)

## Change and acceptance

- 야생 레벨 범위(파티 중앙값 −2~+1, Lv.25 완화, 2~100 제한)는 그대로다. 종을 고르기 전에 이 범위를 정한다.
- 종별 최소 레벨(`local-encounters-v1.json`의 `minimumLevel`)이 범위의 윗값보다 높은 종은 그 조우의 후보에서 빠진다. 일반 등급(C·U·R·E)과 전설·환상(L) 모두 적용한다.
- 빠진 전설의 몫은 기존처럼 일반 포켓몬에 돌아간다. 한 등급의 후보가 모두 빠지면 일반(C) 등급에서 고른다.
- 후보에 남은 종은 지금처럼 `max(최소 레벨, 범위에서 뽑은 레벨)`로 나온다. 따라서 야생 레벨은 범위의 윗값을 넘지 않는다.
- 뮤의 최소 출현 레벨은 5 → 70이다.

예: 파티 중앙값 31(범위 29~32)에서는 코뿌리(42)·프리저(50)가 나오지 않는다. 중앙값 41(범위 39~42)부터 코뿌리가 Lv.42로 나올 수 있다. 뮤츠·뮤는 중앙값 69 이상에서만 나온다.

## Constraints and open decisions

- 원작 근거 없음: PokeAIlday의 밸런싱 정책(`hgss-probability-policy.md`의 앱 정책)이다.
- 이미 잡은 포켓몬과 세이브 형식은 바뀌지 않는다.
- 전설 확률표의 "조우 1회당 확률"은 레벨 조건을 만족할 때의 값이 된다.

## Evidence and completion

- Targeted checks and acceptance evidence: `LocalWildLevelTests.speciesAboveTheWindowAreNotCandidates` (파티 29·30·30·33·35, 배지 5개, 3000 seed에서 Lv.31 초과·코뿌리 없음; Lv.50 파티는 새 세 마리만, Lv.70 파티는 다섯 종). 필터를 빼면 실패하는 것을 확인했다. 전설 확률·교환 테스트는 Lv.70 파티로 옮겼다.
- Verification scope/date and skipped checks: 2026-11-29 `PetDomain` 스킴 전체(581개) 통과. 실제 앱 확인은 하지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: `docs/domain/local-single-player.md`, `docs/domain/battle/kanto-gyms-and-encounters.md`.
- Unresolved follow-ups and their active destination: 서버 권한 세이브의 야생 출현(`services/api`)은 이 변경 범위 밖이다.
