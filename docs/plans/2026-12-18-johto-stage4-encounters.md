# 성도 4단계: 만남(출현표·스타팅·배회 전설) 구현 계획

**Goal:** 성도 포켓몬을 실제로 만날 수 있게 한다. 야생 출현표에 2세대를 넣고, 새 모험에서 6마리 중 스타팅을 고르고, 레드에게 이기면 고르지 않은 지방의 스타팅을 받고, 라이코·앤테이·스이쿤이 배회하고, 루기아·칠색조·세레비가 나온다.

**Architecture:** 출현 등급과 종 목록은 `local-encounters-v1.json`과 `LocalWildEncounterPolicy`, 뽑기·레벨·진화형은 `TrainerGame+LocalEncounter.swift`와 `LocalWildEvolution`에 있다. 배회 전설은 등급을 뽑기 전에 따로 판정하는 단계로 넣고, 깎인 HP·상태는 세이브의 선택 필드로 둔다. 스타팅 규칙은 `TrainerGame.chooseStarter`·`chooseLocalStarter`, 화면은 Presentation의 `Starter*` 파일이다. 레드 보상은 `SpecialTrainer`의 승리 처리에 붙인다.

**Spec:** [2세대(성도) 확장](../specs/2026-12-17-johto-generation.md) 1·2·8절, 작업 순서 4. 화면: [스타팅 가방 개편](../specs/2026-12-18-starter-briefcase-redesign.md)(승인 대기).

**원작 근거:** pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`. 배회 전설의 첫 턴 도망·HP 유지는 원작 배회 규칙(`roamer` 관련 소스)을 구현 전에 찾아 함수 이름을 적는다. 찾지 못하면 "원작 근거 없음"으로 적고 알린다.

## Global Constraints

- **켜는 시점.** 명세 "작업 순서"대로 출현표와 스타팅은 마지막에 켠다. 4단계 기능은 한 곳(`JohtoRelease.isEnabled`처럼 이름 붙인 값 하나)으로 묶어 Release 빌드에서는 꺼 두고, Debug·테스트에서만 켠다. 7단계에서 이 값을 켠다. 꺼져 있을 때 기존 출현·스타팅·레드 승리 결과는 바이트 단위로 같아야 한다.
- 기존 등급 확률(배지별)은 바꾸지 않는다. 종이 늘어 기존 종 하나의 출현율이 내려가는 것은 명세가 받아들인 결과다.
- "초희귀 한 종이 더 흔한 등급의 종보다 자주 나오지 않는다"(`docs/domain/local-single-player.md` 출현 문단)는 배지 0~8 모든 단계에서 지킨다.
- 안농(28모습)과 낮·밤 출현 차이는 6단계다. 4단계 출현표에는 안농을 넣지 않는다.
- 근처 교환·대전 호환은 2단계 규칙(상대 앱이 2세대를 안다고 알린 경우만)을 그대로 쓴다.
- 새 문장은 `L10n.t`와 `localization-en.json`. 커밋·푸시는 사용자 요청 뒤에만 한다.

## 받은 답(2026-12-18 사용자)

| # | 질문 | 답 | 관련 작업 |
| --- | --- | --- | --- |
| 1 | 화염자동차·플레어드라이브가 얼음을 녹이는 원작 동작을 유지할까 | 유지 | 없음(2단계 잔여) |
| 2 | 배지 5개부터 성도 초희귀를 2종 이상 열어 상한을 지킬까 | 연다(각 0.12%) | Task 1 |
| 3 | 카포에라 등급 | 배지 5개 희귀(홍수몬·시라소몬과 같음) | Task 1 |
| 4 | 스타팅 가방 개편 명세 승인 | 추천안대로 승인. 새 가방 그림은 에셋 저장소에 없어 Task 5 전에 그림을 정한다 | Task 5 |

## 정한 것(명세에서 옮김)

| 항목 | 결정 |
| --- | --- |
| 출현 배치 | 명세 1절 표. 아기 포켓몬 8종은 배지 3개부터 낮은 레벨의 희귀(앱의 선택) |
| 진화형 | 지금 규칙(다음 진화형 기준 레벨, 돌·교환·친밀도 진화는 Lv.40) 그대로. `LocalWildEvolution`의 `dex <= 151` 필터를 푼다 |
| 성도 스타팅 야생 | 배지 3개부터 희귀, 최종형은 초희귀 |
| 배회 전설 | 관동 배지 8개 뒤 라이코·앤테이·스이쿤 각각 처음 1%, 한 번 만난 뒤 2%. 등급 뽑기 전에 판정. 첫 턴에 도망, HP·상태 유지. 잡으면 그 몫이 사라진다 |
| 기절시킨 배회 전설 | HP를 회복하고 처음 확률(1%)로 돌아간다(명세 제안) |
| 루기아·칠색조 | 그린과 레드에게 이긴 뒤, 기존 전설과 같은 수준 |
| 세레비 | 그린과 레드에게 이긴 뒤 0.01%(뮤와 같음) |
| 새 모험 스타팅 | 관동 3·성도 3 중 하나. 기존 세이브의 스타팅은 바꾸지 않는다 |
| 레드 보상 | 이기면 고르지 않은 지방의 스타팅 한 마리. 이미 이긴 세이브도 한 번 받는다. 파티가 가득 차면 PC로 |

## Review Focus

1. 기능을 끈 상태에서 기존 테스트 전체와 출현 결과가 같다.
2. 배지 0~8 단계마다 종별 출현율 표를 만들어 상한을 검사하는 테스트가 있다(숫자를 문서 QA에 남긴다).
3. 배회 전설의 HP·상태가 저장·불러오기·배틀 중 종료 뒤에도 남는다. 도망은 첫 턴에만.
4. 레드 보상은 한 번만 준다. 받기 전에 앱을 끄면 다음에 다시 묻는다.
5. 2세대를 모르는 이전 앱과의 교환에서 새로 잡은 성도 포켓몬이 목록에서 흐리게 보인다.

---

### Task 1: 출현표

**Files:** `local-encounters-v1.json`(또는 생성 스크립트), `LocalWildEncounterPolicy.swift`, `LocalWildEvolution.swift`, `TrainerGame+LocalEncounter.swift` · Test: `JohtoEncounterTests.swift`(새 파일), `JohtoEvolutionTests.swift`

- [x] Step 1: 실패하는 테스트. 배지 단계별로 명세 1절 종이 그 등급 후보에 있다. 아기 포켓몬은 배지 3개부터. 모든 배지 단계에서 종별 출현율 상한을 지킨다. 야생 냄새꼬 Lv.40 이상은 아르코·라플레시아로 진화할 수 있다
- [x] Step 2: 구현. 기능을 끄면 지금 표를 그대로 쓴다
- [x] Step 3: PetDomain 전체 통과. 배지별 종 출현율 표를 `docs/qa/`에 남긴다

### Task 2: 배회 전설

**Files:** `TrainerGame+LocalEncounter.swift`, `WildEncounter.swift`, `TrainerGame+Codec.swift`(선택 필드), 배틀 첫 턴 도망 처리(`TrainerGame+LocalBattleTurn.swift`) · Test: `JohtoRoamingLegendTests.swift`(새 파일)

- [x] Step 1: 원작 배회 규칙 함수를 찾아 이 계획에 적는다
  - 원작(e1d5a46)은 라이코·앤테이만 배회한다(스이쿤은 고정 조우, `include/constants/roamer.h`). 앱은 명세대로 세 마리.
  - `Save_CreateRoamerByID`(`src/field_roamer.c`): Lv.40으로 만들고 HP·상태를 저장 → 앱도 처음 만날 때 Lv.40(레벨 범위가 더 높으면 그 레벨)으로 만들고 같은 개체를 계속 쓴다.
  - `initRoamingWildmon`(`src/field/encounter_check.c`): 저장된 HP·상태로 야생을 만든다. 출현은 지도(`getRandomActiveRoamerInCurrMap`, 같은 맵이면 50%) → 앱은 조우당 1%/2% 확률(원작에 없는 앱의 선택).
  - `ov02_BattleExit_HandleRoamerAction`(`asm/overlay_02_02248728.s`): 잡으면 삭제(상태 1), 기절시키면 삭제(상태 2, 전당 등록 뒤 다시 생성), 그 밖에는 HP·상태만 저장 → 앱은 기절 시 바로 1%로 돌아간다(명세 제안).
  - `trainer_ai.c`: 배회 배틀(`BATTLE_TYPE_ROAMER`)은 AI 플래그 `AI_29`. 도망 스크립트 자체는 이 리비전에서 디컴파일되지 않아 "첫 턴 도망"은 명세 규칙으로 둔다. 도망 문구는 `subscript_0230_RunAwayWildMon`.
  - `BattleControllerPlayer_CalcExecutionOrder`: 가방·교체가 먼저, 나머지는 배틀러 순서(플레이어 먼저)이고 같은 행동끼리만 스피드로 정렬 → 플레이어가 기술을 고르면 배회 전설의 도망보다 먼저 쓴다(AI의 도망이 RUN 입력이라는 가정).
- [x] Step 2: 실패하는 테스트. 배지 8개 전에는 나오지 않음, 1%→만난 뒤 2%, 첫 턴 도망, HP·상태 유지와 저장, 잡으면 사라짐, 기절시키면 회복·1%로
- [x] Step 3: 구현과 통과

### Task 3: 루기아·칠색조·세레비

**Files:** `local-encounters-v1.json`(`johtoSpecies`의 L 세 줄), `LocalBattleCatalog.swift`, `TrainerGame+LocalEncounter.swift` · Test: `JohtoLegendaryTests.swift`(새 파일)

- [x] Step 1: 실패하는 테스트. 그린·레드 승리 전에는 나오지 않음, 승리 뒤 확률, 종당 한 마리
  - 2026-12-18: 관동 다섯 종과 같은 경로(`localUniqueEncounter`, `uniqueSpeciesNames(johto:)`)를 쓰고, 관동 L 몫을 나누지 않도록 따로 굴린 10,000칸에서 정한다. 루기아·칠색조 각 5칸(뮤츠와 같은 0.05%), 세레비 1칸(뮤와 같은 0.01%), 하한 Lv.70.
- [x] Step 2: 구현과 통과

### Task 4: 스타팅·레드 보상 규칙(도메인)

**Files:** `TrainerGame.swift`(`chooseStarter`), `TrainerGame+LocalEncounter.swift`(`chooseLocalStarter`), `SpecialTrainer.swift`, `TrainerGame+Codec.swift` · Test: `JohtoStarterTests.swift`(새 파일)

- [x] Step 1: 실패하는 테스트. 6마리 모두 고를 수 있다(기능을 끄면 관동 3마리만), 고른 지방을 세이브에 남긴다. 레드 승리 뒤 고르지 않은 지방의 세 마리 중 하나를 한 번만 받는다. 이미 이긴 세이브도 받는다. 파티 6마리면 PC로 간다
- [x] Step 2: 구현과 통과

### Task 5: 스타팅 화면과 레드 보상 화면

[스타팅 가방 개편 명세](../specs/2026-12-18-starter-briefcase-redesign.md)를 승인받은 뒤 그 명세의 작업 목록을 따른다.

- [x] Step 1: 명세 승인
- [x] Step 2: 명세의 수용 기준을 측정 테스트로 쓰고 구현
- [x] Step 3: `make ui-check`, `ui-qa` 검수(새 화면), `make macos-audit-en` (2026-12-18: `ui-qa` 2회 완료, 나머지 둘은 2026-12-19 7단계에서 통과)

### Task 6: 실제 앱 확인

- [x] Step 1: 격리 홈에서 새 모험 → 성도 스타팅 → 배지 3개 세이브의 야생 출현, 배지 8개 세이브의 배회 전설, 레드 승리 세이브의 보상을 확인하고 `docs/qa/`에 기록 (2026-12-18: 새 모험·성도 스타팅·레드 보상 확인, 기록은 스타팅 가방 명세의 Evidence. 배지 3개 야생과 배지 8개 배회 전설은 남음). 2026-12-19 7단계 후보 빌드로 배지 3개 야생(12번 중 성도 종 4번)과 레드 보상이 메인 메뉴에서 바로 뜨는 것을 확인([7단계 기록](../qa/2026-12-19-johto-stage7-release-candidate.md)). 배회 전설은 확률이라 실제 앱으로 보지 못했고 `JohtoRoamingLegendTests`가 확인한다
- [x] Step 2: 기능을 끈 Release 설정으로 기존 세이브를 열어 출현·스타팅이 바뀌지 않았는지 확인 (2026-12-19: 7단계에서 성도를 모든 빌드에서 켜서 해당하지 않게 됐다. 대신 0.3.17 세이브를 0.4.0으로 열어 그대로인지 확인했다. [7단계 기록](../qa/2026-12-19-johto-stage7-release-candidate.md))

## 4단계에 남은 것 (2026-12-18)

2026-12-19 7단계에서 실제 앱 항목(배지 3개 야생, 레드 보상, 기존 세이브)을 후보 빌드로 확인했다. 배회 전설은 테스트로만 확인한다.

Task 5의 화면 구현과 스타팅·레드 보상의 실제 앱 확인은 끝났다. 아래는 아직 하지 않았다.

- 배지 3개 세이브의 야생 출현과 배지 8개 세이브의 배회 전설을 실제 앱에서 확인(Task 6 Step 1의 나머지)
- 성도를 끈 Release 설정에서 기존 세이브가 그대로인지 확인(Task 6 Step 2)
- `make ui-check`(레이아웃 측정)와 `make macos-audit-en`(영어 화면)(Task 5 Step 3의 나머지)
- 4단계 전체에 대한 최종 검토
- 레드 보상 화면이 메인 메뉴에서 바로 뜨는지 실제 앱에서 다시 확인(2026-12-18 수정 뒤 테스트로만 확인)
- 2026-12-18에 측정 방식을 고친 두 테스트(`PetDisplayPreferencesTests`의 이름표 가운데, `RecoveryItemConfirmationTests`의 배틀 상처약)는 고친 뒤 돌리지 않았다
