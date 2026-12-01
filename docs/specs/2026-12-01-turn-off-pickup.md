# Change spec: 픽업 중지

Status: Implementing
Owner: sumi-0011
Approval: 이슈 [#3](https://github.com/char-labs/PokeAIlday/issues/3). 오너가 2026-11-28 댓글로 픽업을 당장 중지하고 도구 종류가 많아지면 더 진행하자고 했다. 2026-11-30 별도로 해 달라고 답했다.
Current contract: [특성 지원 현황](../domain/local-ability-support.md), [로컬 모험](../domain/local-single-player.md)

## Change and acceptance

픽업이 줍는 도구 중 일부는 가방 목록에 없어 「맡다」로 가방에 넣을 수 없다. 도구 종류가 늘 때까지 줍기를 멈춘다.

1. 픽업 포켓몬은 야생·트레이너 승리나 포획 뒤 도구를 얻지 않는다.
2. 이미 주워서 지닌 도구는 지우지 않는다.
3. 픽업은 특성으로 남고 이름과 저장값이 바뀌지 않는다.

비목표: 픽업 도구 추가(이슈 #3 본문의 14종, 보류). 야생 승리 하트비늘 드롭 확률(1/15)은 그대로다.

## Constraints and open decisions

- 세이브 형식과 통신대전 규칙은 바뀌지 않는다. 통신대전에는 원래 픽업이 없다.
- 픽업 도구 표는 코드에서 지웠다. 다시 켤 때는 이 변경 직전의 `LocalAbilityLifecycle.pickup`을 git 기록에서 되살린다.

## Evidence and completion

- Targeted checks and acceptance evidence: `BattleHeldItemTests.pickupFindsNothingAfterABattle`이 야생 승리·관장 승리·포획을 난수 60개로 보고, 저장 후 다시 열어도 지닌 도구와 픽업 특성이 그대로인지 본다. 야생 승리와 포획은 변경 전에 실패하는 것을 확인했다. 관장 승리와 저장 확인은 나중에 더해 변경 전 실패는 확인하지 않았다.
- Verification scope/date and skipped checks: 2026-12-01 Xcode 27.2 `PetDomain` 전체 통과, 앱 Debug 빌드 성공. 화면 변경이 없어 앱 조작은 하지 않았다. `make macos-test`는 돌리지 않았다.
- Current contracts/tests/ADR/QA updated with valid intent, constraints and limits: 위 현재 계약 두 문서.
- Unresolved follow-ups and their active destination: 픽업 재개와 도구 추가는 이슈 #3.
