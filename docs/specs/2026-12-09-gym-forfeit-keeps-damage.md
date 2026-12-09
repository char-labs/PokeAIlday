# Change spec: 관장전 포기는 회복하지 않기

Status: Verified (2026-12-09 테스트·실제 앱)
Owner: char-yb
Approval: 2026-12-09 사용자 요청 "관장 대결 시 포기하기는 돈을 잃는 건 그대로 정책 유지하되, 체력, PP, 상태 이상 회복은 하지 않도록 해줘". 포기 뒤 대사는 두 안 중 "암전은 유지"를 골랐다.
Current contract: [관동 체육관과 출현](../domain/battle/kanto-gyms-and-encounters.md), [로컬 싱글플레이](../domain/local-single-player.md)

## Change and acceptance

1. 관장·그린·레드전 포기의 소지금 손실은 그대로다(재대결은 0).
2. 포기 뒤 대사는 손실 → "…… ……" → 암전 → "눈앞이 깜깜해졌다!"까지만 나온다. 포켓몬센터 복귀("상처 입고 쓰러진 포켓몬을 보호하며…")와 "포켓몬의 체력이 모두 회복되었다!"는 나오지 않는다.
3. 포켓몬의 HP·PP·상태 이상은 배틀이 끝난 그대로 남는다. 변신 등 배틀 한정 상태와 대타는 지금처럼 풀린다. 대표가 기절해 있으면 다음 살아 있는 포켓몬이 대표가 된다.
4. 포기 패배 안내의 "포켓몬은 모두 회복돼요."는 "포켓몬은 회복되지 않아요."로 바꾼다.
5. 함께 고친 것: 배틀 화면(두 화면 높이)에서 포기 확인 대화 창이 아래 화면 가운데에 뜨던 것을 아래 끝에 붙인다.

## Constraints and open decisions

- 원작에는 관장전 포기가 없다. 원작에 없는 앱의 선택이다. 암전 대사는 원작 전멸 패배 연출을 그대로 빌린다.
- 전멸 패배는 지금처럼 포켓몬센터 복귀와 전원 회복을 받는다.

## Evidence and completion

- Targeted checks and acceptance evidence: `PetDomainTests/LocalGymPrizeTests/forfeitTakesTheDefeatPenaltyItAnnounced`(손실, 암전 대사, 복귀·회복 대사 없음, HP 1·PP 0·독 유지).
- Verification scope/date and skipped checks: 2026-12-09 단위 테스트와 실제 앱(Debug, 번들 ID를 바꾼 QA 사본, 격리 홈, 설치판 세이브 사본). 그린전에서 명령 화면과 괴력몬이 쓰러진 강제 교대 화면 모두 포기 확인창이 아래 끝에 붙었다. 포기 뒤 "상금으로 ¥56을 건네주었다!" → "…… ……" → "눈앞이 깜깜해졌다!"로 끝났고 복귀·회복 대사는 없었다. 저장된 괴력몬은 HP 0·쓴 PP 그대로였고 대표가 이상해꽃으로 바뀌었다. 같은 날 배포한 v0.3.10 앱에서 비주기전 포기도 확인했다: 확인창이 아래 끝에 붙고, 패배 대사 뒤 회복 없이 HP·PP가 그대로 남았다([설치·업데이트 QA](../qa/2026-11-23-macos-install-upgrade.md#0310-배포본-추가-확인2026-12-09)).
- Current contracts/tests/ADR/QA updated: 위 두 계약 문서, [관장 도전 확인](2026-11-28-gym-challenge-confirmation.md).
- Unresolved follow-ups: 없음.
