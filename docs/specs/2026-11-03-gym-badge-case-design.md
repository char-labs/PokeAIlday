# Feature Spec: 관장 배지 보관함

> Status: Approved
> Owner: PokeAIlday
> Last verified against code: 2026-11-03
> Related plan: `../plans/2026-11-03-gym-badge-case-implementation.md`

## Intent

상점 티어의 계정 단위 해금은 관장전 승리로만 얻는 배지에 연결한다. macOS 펫은
작은 floating UI이므로 배지·상점·가방을 상태 popover에서 열 수 있어야 한다.
상점은 야생전의 회복, 기술 PP 관리, 포획 전략을 지원하며, 관장전 승리는 유일한
배지 지급 경로다.

## MVP scope

- Kanto 8개 관장 배지의 순서, 이름, 표시 순서를 local game domain에 정의한다.
- `TrainerGame.applyGymBattleResult(_:)`는 관장전 결과 adapter가 호출할 유일한 지급 명령이며,
  다음 배지에 대한 승리 결과만 지급한다.
- 같은 배지는 한 번만 지급되며, 순서가 앞선 배지 없이 다음 배지를 지급할 수 없다.
- `earnedGymBadges`와 `gymBadgeTier`는 persistence 대상이다.
- 펫 상태 popover에 `배지 케이스` 버튼을 추가하고, locked/earned state, 획득 일시,
  현재 상점 티어 문구를 표시한다.
- `Inventory`는 볼·회복품·PP 아이템의 수량을 소유하고, 기존 `balls`, `potions`,
  `ethers` 저장값을 처음 decode할 때 이관한다.
- `StoreCatalog`는 상품 가격, 필요 배지 tier, 필요 활성 펫 레벨을 고정한다. 구매는
  두 해금 조건과 잔액을 모두 만족할 때만 돈을 차감하고 item stack을 증가시킨다.
- 볼은 몬스터볼(1.0x), 슈퍼볼(1.5x), 하이퍼볼(2.0x)을 제공한다. HP·종별 포획률·볼
  배율에 따라 seed 기반 4회 흔들림 포획 결과를 만든다. 던진 볼은 성공·실패와 무관하게
  하나를 소비하며, 실패는 상대 턴을 진행한다.
- 상처약(20), 좋은상처약(50), 고급상처약(200), 풀회복약(전체)은 전투 중 턴을
  소모한다. 에테르(10 PP), 맥스에테르(전체 PP)는 선택 기술 또는 첫 PP 부족 기술을
  회복한다. PP에이드는 전투 밖에서 선택 기술의 최대 PP를 20%씩 최대 3회 올린다.

## Policies

1. 배지는 관장전 승리 `GymBattleResult`만 `applyGymBattleResult(_:)`에 전달한다. 토큰·XP·펫 레벨·상점
   구매는 배지를 지급하지 않는다.
2. 계정의 `gymBadgeTier`는 획득한 연속 배지 수다. 배지 순서가 맞지 않는 지급은 무시한다.
3. StoreOffer의 해금 조건은 `requiredBadgeTier <= gymBadgeTier`와 활성 펫의
   최소 레벨을 함께 검사한다. 이미 소유한 소모품의 사용에는 이 조건을 적용하지 않는다.
4. 배지 보관함은 상태 조회만 하며, 획득 연출과 관장전 전투는 후속 기능이다.
5. 구매 해금은 `requiredBadgeTier <= gymBadgeTier` 그리고
   `requiredPetLevel <= activePet.level`을 동시에 만족해야 한다. 이미 보유한 item의
   사용은 해금 조건을 다시 확인하지 않는다.

## UI behavior

- 펫 클릭 → 상태 popover → `배지 케이스`를 선택한다.
- 같은 popover에서 `상점`, `가방`을 연다. 상점은 볼·회복·PP 진열대를, 가방은 현재
  보유 수량을 보여준다.
- 야생전에는 볼과 전투 사용 가능 회복품만 담은 가방이 나타난다. PP에이드는 비활성화한
  안내 문구로 남긴다.
- case는 2열 grid의 8개 배지를 보여준다. 획득한 배지는 금색 icon과 획득일, 미획득
  배지는 흐린 자물쇠와 다음 관장 안내를 보인다.
- 접근성 label은 각 배지의 획득 여부와 이름을 포함한다.
- popover를 닫거나 다른 게임 화면을 열면 case를 닫는다.

## Non-goals

- 실제 관장/NPC 배틀 UI·AI와 결과 생성
- 기존 로컬 저장 게임에 임의 배지 부여
- 상태 이상, 특수 볼, 판매/환불, 서버 동기화와 HGSS의 모든 지역·스토리 재현

## 2026-11-06 확장

실제 관장전·서버 배지 지급·출현 해금의 현재 동작은 [관동 체육관 스펙](../archive/specs/2026-11-06-kanto-gyms-and-encounters.md)으로 확장한다. 이 문서의 관장전 미구현/서버 미연결 non-goal은 당시 범위이며 현재 상태를 나타내지 않는다. 이전 로컬 배지는 표시 기록으로 보존하고 서버 검증 진행만 새 해금에 사용한다.
