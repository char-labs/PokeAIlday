# Change spec: 비주기 첫 관장전의 기술을 직접 정하기

Status: Implemented (테스트 확인, 실제 앱 대전 확인 남음)
Owner: char-yb
Approval: 2026-12-09 사용자 요청. 팬텀을 선봉으로 세웠더니 비주기 파티가 팬텀을 거의 공격하지 못했다. 원인과 대안 세 가지를 보고했고, 사용자가 "1번대로 해줘"로 1번(비주기 기술을 직접 정하기)을 골랐다.
Current contract: [관동 체육관과 출현](../domain/battle/kanto-gyms-and-encounters.md)

## Change and acceptance

관장 기술은 그 레벨까지의 HGSS 레벨업 기술 중 마지막 4개였다. 비주기 파티는 노말·격투·땅 기술 위주여서, 4세대 규칙에서 고스트 타입이면서 특성이 부유인 팬텀에게 거의 다 막혔다(닥트리오는 맞는 기술이 하나도 없었고, 니드퀸·니드킹은 효과가 1/4인 독침만 맞았다).

1. 비주기 첫 관장전의 종·레벨·순서·IV·성격은 그대로 두고, 기술만 아래처럼 정한다.

   | 포켓몬    | 기술                                 |
   | --------- | ------------------------------------ |
   | 뿔카노45  | 스톤에지, 지진, 맹독, 돌진           |
   | 닥트리오42 | 지진, 기습, 스톤에지, 베어가르기     |
   | 니드퀸44  | 대지의힘, 냉동빔, 섀도볼, 10만볼트   |
   | 니드킹45  | 대지의힘, 섀도볼, 화염방사, 10만볼트 |
   | 코뿌리50  | 지진, 스톤에지, 섀도크루, 암해머     |

2. 모든 기술은 그 종(또는 이전 진화 단계)이 그 레벨까지 레벨업으로 배우거나 HGSS 기술머신으로 배울 수 있는 기술이다.
3. 다른 7명의 관장은 지금처럼 레벨업 기술을 자동으로 고른다.

## Constraints and open decisions

- 1세대 원작의 비주기 기술을 재현한 것이 아니다. 앱이 난이도를 맞추려고 정한 구성이다.
- 이미 진행 중인 비주기전은 시작할 때 정해진 기술을 그대로 쓴다. 새로 도전할 때부터 적용된다.

## Evidence and completion

- Targeted checks and acceptance evidence: `PetDomainTests/GymProgressTests` — 비주기 상대 기술이 위 표와 같고, 모두 배울 수 있는 기술이며 실행 가능하고, 다른 관장의 기술은 레벨업 자동 선택과 같다.
- Verification scope/date and skipped checks: 2026-12-09 단위 테스트만 확인했다. 실제 앱에서 비주기전은 하지 않았다.
- Current contracts/tests/ADR/QA updated: [관동 체육관과 출현](../domain/battle/kanto-gyms-and-encounters.md).
- Unresolved follow-ups: 없음.
