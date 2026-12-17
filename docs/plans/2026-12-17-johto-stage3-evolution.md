# 성도 3단계: 진화 구현 계획

**Goal:** #1~251의 진화를 원작 하트골드대로 잇는다. 레벨, 배루키, 태양의돌, 지닌 도구 교환, 친밀도(이브이 낮·밤 포함)로 진화하고, 진화 도구를 BP로 살 수 있다.

**Architecture:** 진화 규칙은 `KantoSpecies`(레벨·돌·교환 표)에 둔다. 레벨업 때 진화 조건(공격·방어, 친밀도, 시간)은 `PetProgression.EvolutionConditions`로 넘겨 받는다. 레벨업을 부르는 경로는 지금처럼 `PetProgression` 하나로 모인다. 친밀도는 `GamePokemon.friendship`(선택 필드)에 둔다.

**Spec:** [2세대(성도) 포켓몬 확장](../specs/2026-12-17-johto-generation.md) 3절 진화, 작업 순서 3

**원작 근거:** pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`의 `files/poketool/personal/evo.json`(진화 표), `personal.json`(기본 친밀도), `src/pokemon.c` `sFriendshipModTable`(친밀도 증감).

## Global Constraints

- **2세대 포켓몬은 아직 게임에 나오지 않는다.** 출현표, 스타팅, 트레이너 파티는 4·5단계다. 야생 진화(`LocalWildEvolution.nextForms`)는 #152 이상으로 가는 진화를 4단계까지 넣지 않는다. 넣으면 야생 냄새꼬가 아르코로, 롱스톤이 강철톤으로 나온다.
- #1~151 사이의 기존 진화와 배틀 결과는 바꾸지 않는다.
- 새로 보이는 문장은 `L10n.t`를 쓰고 `localization-en.json`에 영어를 넣는다.
- 커밋·푸시는 사용자 요청 뒤에만 한다.

## 정한 것

| 항목 | 결정 | 근거 |
| --- | --- | --- |
| 레벨 진화 | `evo.json`의 `EVO_LEVEL` 중 #152 이상이 관련된 31개. 뽀뽀라·에레키드·마그비 Lv.30 포함 | 원작 |
| 배루키 | Lv.20 이상에서 레벨업할 때 공격>방어 시라소몬, 공격<방어 홍수몬, 같으면 카포에라. 실제 능력치를 비교 | 원작 `EVO_LEVEL_ATK_*` |
| 태양의돌 | 냄새꼬→아르코, 해너츠→해루미. 상점은 다른 돌과 같은 4,200원·배지 4·Lv.25, BP 24 | 명세 |
| 지닌 도구 교환 | 근처 교환으로 받은 포켓몬이 맞는 도구를 지니고 있으면 진화하고 도구는 없어진다 | 원작 `EVO_TRADE_ITEM` |
| 진화 도구 BP | 금속코트·왕의징표석 32, 용의비늘·업그레이드 24 | 명세 결정 4 |
| 도구 배틀 효과 | 금속코트: 강철 기술 1.2배. 왕의징표석: 공격 기술이 맞으면 10%로 풀죽음 | 명세 제안, 원작 |
| 친밀도 기본값 | 잡거나 받을 때 종의 기본 친밀도(대부분 70, 일부 35·0·100·140) | 원작 `personal.json` |
| 친밀도 증감 | 레벨업 +5/+3/+2, 영양 드링크 +5/+3/+2, 관장·보스 배틀 승리 +3/+2/+1, 기절 −1 (각각 친밀도 0~99/100~199/200~255) | 원작 `sFriendshipModTable` |
| 친밀도 진화 | 친밀도 220 이상에서 레벨업하면 진화. 이브이는 04:00~19:59 에브이, 20:00~03:59 블래키 | 원작, 명세 |
| 은혜갚기 | 위력 = 친밀도 × 10 / 25(최소 1) | 원작. 화풀이는 앱에 없는 기술이다 |
| 교환으로 받은 포켓몬 | 친밀도를 종의 기본값으로 되돌린다 | 원작 |

## 사용자 결정(2026-12-17)

1. **기존 포켓몬의 친밀도:** Lv.5부터 지금 레벨까지 레벨업으로 올랐을 값(`PetProgression.grownFriendship`). 원작 구간(+5/+3/+2)을 따르므로 Lv.40은 187, Lv.72부터 255다. 질문할 때 "Lv.40이면 대개 255"라고 말한 것은 틀린 설명이었다.
2. **활동 친밀도:** 야생 조우 게이지가 찰 때마다 파티 전체 +1. 원작 걷기의 50% 확률은 쓰지 않는다(원작에 없는 앱의 선택).

원작 근거: 증감 값은 `sFriendshipModTable`, 기절 큰 감소 조건은 `AdjustFriendshipOnBattleFaint` 주석(상대가 30레벨 이상 높음), 트레이너 포켓몬 255는 `TrMon_FrustrationCheckAndSetFriendship`, 은혜갚기 위력은 친밀도×10/25. 기절·리그 배틀 증감을 부르는 원작 호출 위치는 디컴파일 소스에서 찾지 못했다(원작 근거: 표와 상수 주석만).

## Review Focus

1. 진화 취소(B) 뒤 다음 레벨업에서 다시 진화를 묻는가. 친밀도·배루키 진화도 같아야 한다.
2. 이브이가 친밀도 220 이상에서 밤에 레벨업: 블래키. 낮: 에브이. 친밀도 219: 진화하지 않음.
3. 지닌 도구 교환 진화는 기존 교환 진화(윤겔라 등)와 같은 화면·취소 규칙을 따르고, 도구는 진화가 끝날 때만 없어진다.
4. 야생 진화 표와 출현 확률이 바뀌지 않음(`LocalWildEvolution.nextForms`가 #151 이하만).

---

### Task 1: 레벨 진화와 배루키

**Files:** `KantoSpecies.swift`, `PetProgression.swift`, `GamePokemon.swift`, `TrainerGame*.swift`(레벨업 경로), `LocalWildEvolution.swift` · Test: `JohtoEvolutionTests.swift`(새 파일), `JohtoDataTests.swift`

- [x] Step 1: 실패하는 테스트. 치코리타 Lv.15→16 진화 대기, 메리프 Lv.14→15, 뽀뽀라 Lv.30→루주라, 배루키 세 갈래, 야생 진화 표에 #152 이상 없음
- [x] Step 2: 구현. 레벨 진화 31개, 배루키 규칙(`EvolutionConditions` 대신 `PetProgression.levelUpTarget`과 `evolutionStats`로 구현)
- [x] Step 3: PetDomain 전체 통과

### Task 2: 태양의돌

**Files:** `Inventory.swift`, `EvolutionStone.swift`, `StoreCatalog.swift`, `TrainerGame+BattlePoints.swift`, Presentation `ItemEffectDescription.swift` · Test: `EvolutionStoneTests.swift`

- [x] Step 1: 실패하는 테스트. 냄새꼬+태양의돌→아르코, 냄새꼬+리프의돌→라플레시아 유지, 해너츠→해루미, 상점·BP 가격
- [x] Step 2: 구현과 설명 문구
- [x] Step 3: 통과

### Task 3: 지닌 도구 교환 진화와 BP 판매

**Files:** `Inventory.swift`, `KantoSpecies.swift`, `PetProgression.swift`, `TradeExchange.swift`, `TrainerGame+BattlePoints.swift`, 배틀 도구 효과 파일, Presentation 교환 확인 화면 · Test: `TradeExchangeTests.swift`, `LocalHeldItemTests`

- [x] Step 1: 실패하는 테스트. 금속코트를 지닌 롱스톤을 받으면 강철톤 진화 대기, 진화하면 도구가 없어짐, 취소하면 도구 유지. 도구 없이 받은 롱스톤은 진화하지 않음. 교환 확인 화면 안내. 금속코트·왕의징표석 배틀 효과
- [x] Step 2: 구현
- [x] Step 3: 통과

### Task 4: 친밀도

**Files:** `GamePokemon.swift`, `PetProgression.swift`, `TrainerGame*.swift`, `LocalCombat.swift`(은혜갚기), `TradeExchange.swift`, 저장 코덱 · Test: `FriendshipTests.swift`(새 파일)

- [x] Step 1: 실패하는 테스트. 기본값, 증감 표, 220 진화 7종, 이브이 낮·밤 경계(19:59/20:00/03:59/04:00), 은혜갚기 위력, 교환 뒤 기본값, 저장·불러오기
- [x] Step 2: 구현(사용자 결정 1·2 반영)
- [x] Step 3: 통과(PetDomain 819개)

### Task 5: 화면과 실제 앱 확인

- [x] Step 1: 가방·BP 창구의 새 도구 그림과 설명, 교환 확인 화면을 `make ui-check`로 확인(145개 통과, 2026-12-18)
- [x] Step 2: 실제 앱(격리 홈)에서 레벨·돌·교환·친밀도 진화를 하나씩 확인하고 `docs/qa/`에 기록([QA](../qa/2026-12-18-johto-stage3-evolution.md). 이브이·교환 진화는 테스트로만 확인)
