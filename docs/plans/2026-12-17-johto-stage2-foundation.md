# 성도 2단계: 251종 기반 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 앱이 #152~251 포켓몬을 온전한 개체로 다루게 한다. 이름, 레벨업 기술, 새 기술 32개와 특성 14개의 효과, 하트비늘, 교환 검증, 저장까지 251종으로 맞춘다.

**Architecture:** 1단계에서 넣은 JSON을 기존 카탈로그(`KantoSpecies`, `LocalMoveCatalog`)에 잇는다. 진화 전 단계는 `evolvesFrom` 하나로 판단하고 하트비늘과 교환 검증이 같은 함수를 쓴다. 새 기술은 기존 핸들러에 연결하고, 맞는 핸들러가 없는 것만 `LocalAdvanced*` 파일에 더한다.

**Tech Stack:** Swift(PetDomain, Swift Testing), Python 카탈로그 스크립트.

**Spec:** [2세대(성도) 포켓몬 확장](../specs/2026-12-17-johto-generation.md) 3절 하트비늘, 호환성, 작업 순서 2

## Global Constraints

- **2세대 포켓몬은 아직 게임에 나오지 않는다.** `local-encounters-v1.json`, 스타팅, 트레이너·관장 파티를 바꾸지 않는다.
- 진화 동작은 3단계다. `KantoSpecies.levelEvolutions`, `tradeEvolutions`, `stoneEvolutions`에 2세대 진화를 넣지 않는다. 넣으면 야생 진화 계산(`LocalWildEvolution.nextForms`)이 함께 바뀐다.
- #1~151의 값, 레벨업 기술, 배틀 결과는 바꾸지 않는다. 예외는 명세가 정한 하트비늘 확장과, 손가락흔들기가 새 기술도 부르는 것뿐이다.
- 배틀 규칙의 기준은 pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`다. `git -C build/hgss-pret show HEAD:<경로>`로 읽는다. 효과 스크립트 번호는 앱의 `effectId`에서 1을 뺀 값이다(참기 `effectId` 27은 `effect_script_0026.s`). 이 계획의 값과 소스가 다르면 소스를 따르고 보고서에 적는다.
- 배틀은 1:1뿐이다. 더블배틀 전용 동작은 넣지 않는다.
- 새로 보이는 문장은 `L10n.t`를 쓰고 `localization-en.json`에 영어를 넣는다. 조사는 `{name|은/는}` 형식을 쓴다.
- 타입 이름 `KantoSpecies`는 그대로 둔다. 다른 세션의 작업과 충돌하고 동작에는 영향이 없다.
- 커밋, 푸시, 하위 에이전트 호출, `pkill`은 하지 않는다. Task 1~3은 2026-12-17 main에 들어갔다. 이어서 할 때는 최신 main에서 작업한다. `build/`의 원본 자료에는 쓰지 않고 임시 파일은 `build/johto-work/`에 둔다. 테스트는 `taskpolicy -b`로 돌린다.
- Swift Testing에서 테스트 하나만 고를 때는 이름 뒤에 `()`를 붙인다. 파일을 더하면 `tuist generate --no-open`을 먼저 돌린다.

테스트 명령(아래에서 "PetDomain 테스트"):

```bash
cd apps/macos && taskpolicy -b xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetDomain \
  -destination 'platform=macOS' -derivedDataPath build/DerivedData test
```

## 정한 것

| 항목 | 결정 | 이유 |
| --- | --- | --- |
| 저장 버전 | 2세대 내용이 든 세이브만 3으로 쓴다. 없으면 지금처럼 2로 쓴다 | 이전 앱은 3을 열지 않고 "더 새로운 앱에서 만든 저장본입니다"라고 안내하며 원본을 보존한다. 2세대를 만나지 않은 사람은 이전 버전으로 돌아갈 수 있다 |
| 교환 호환 | 상대가 2세대를 읽는다고 알리지 않으면, 이전 앱의 규칙(151종 계보와 기술)으로도 합법인 포켓몬만 내놓는다 | 피카츄가 피츄의 애교부리기를 떠올린 경우처럼 1세대 포켓몬도 이전 앱에서 조작으로 보일 수 있다 |
| 스케치 | 배운 기술은 배틀 뒤에도 남는다. 루브도는 스케치할 수 있는 모든 기술이 합법이다 | 원작과 같다 |
| 손가락흔들기 | 새 기술 중 원작에서 부를 수 있는 것은 부른다 | 원작과 같다 |
| 새 기술의 기술머신 | 팔지 않는다 | 명세에 없다 |

## Review Focus

1. 이전 앱과 교환할 때 하트비늘로 아기 포켓몬 기술을 떠올린 1세대 포켓몬: 내놓기 전에 업데이트 안내가 나와야 하고 상대에게 조작으로 거절되면 안 된다(Task 2).
2. 2세대 포켓몬이 파티가 아니라 PC, 잡은 직후 대기, 미완료 교환, 진행 중 조우에만 있는 세이브: 모두 저장 버전 3이어야 한다(Task 2).
3. 마지막 한 마리로 유턴을 쓴 경우와 유턴으로 상대를 쓰러뜨린 경우: 배틀이 멈추지 않아야 한다(Task 4).
4. 변신한 상태에서 스케치를 쓰거나 스케치한 기술을 이미 아는 경우: 실패하고 기술 칸이 망가지지 않아야 한다(Task 5).
5. 모래날림 포켓몬끼리 마주하거나 교체로 다시 나온 경우: 날씨가 한 번만 바뀌고 안내도 한 번만 나와야 한다(Task 6).

---

### Task 1: 종 목록과 기술 카탈로그를 251종으로

**Files:**
- Modify: `apps/macos/Projects/Domains/Pet/Domain/Sources/KantoSpecies.swift`, `LocalMoveCatalog.swift`, `LocalBattleCatalog.swift`, `PokemonDisplayName.swift`, `MoveInformation.swift`, `TrainerGame+Codec.swift:69`
- Test: `JohtoDataTests.swift`, `KantoSpeciesTests.swift`, `MoveInformationTests.swift`, `ServerPokemonTests.swift`, 151을 단언하는 나머지 테스트

**Interfaces:**
- Produces: `KantoSpecies.catalog`(251종, 영어 이름은 `local-species-v1.json`과 같음), `LocalMoveCatalog.data.species`(251종), `LocalMoveCatalog.data.moves`(기존 순서 뒤에 새 기술 32개, ID 오름차순), `PokemonDisplayName`의 한국어 이름 251개, `MoveInformation.catalog`의 새 기술 32개.

- [x] **Step 1: 실패하는 테스트 쓰기.** `JohtoDataTests`의 `johtoDataStaysUnreachable`과 `metronomePoolIsUnchanged`를 바꾸고 나머지를 더한다.

```swift
@Test func johtoSpeciesResolveButStayOutOfEncounters() {
    #expect(KantoSpecies.catalog.map(\.dexNumber) == Array(1...251))
    #expect(KantoSpecies.catalog.map(\.name) == LocalBattleCatalog.stats.species.map(\.name))
    #expect(LocalBattleCatalog.encounters.species.allSatisfy { $0.dexNumber <= 151 })
    #expect(KantoSpecies.catalog.dropFirst(151).allSatisfy { $0.evolution == nil && $0.tradeEvolution == nil })
    #expect(LocalWildEvolution.nextForms.values.flatMap { $0 }.allSatisfy { $0.dex <= 151 })
}
@Test func everyLearnsetReachesTheMoveCatalog() {   // LocalMoveCatalog의 251종 레벨업 기술 == local-battle-v1.json, 모든 moveId가 data.moves에 있음
}
@Test func johtoPokemonGetLevelUpMovesStatsAndKoreanNames() {
    // Chikorita Lv.10: 기술이 비어 있지 않고 serverStats.dexNumber == 152, 특성 있음
    // PokemonDisplayName.name(for: "Chikorita", language: .korean) == "치코리타", "Celebi" → "세레비"
}
@Test func recentJohtoEncountersSurviveReload() { } // recentWildSpecies [152, 251]을 인코딩·디코딩하면 그대로, 252는 빠짐
```

- [x] **Step 2:** PetDomain 테스트의 `JohtoDataTests`만 돌려 실패를 확인한다.
- [x] **Step 3: 구현.** 이름 100개는 기존 목록 끝에 붙인다. 한국어 이름은 `build/johto-work/pokeapi-csv/pokemon_species_names.csv`의 한국어(`local_language_id` 3)를 쓴다. 레벨업 기술은 `LocalBattleCatalog.Types`에 `learnset: [LocalMoveCatalog.Entry]`를 디코딩해 152 이상만 잇고, 내장 JSON은 건드리지 않는다. 새 기술은 `LocalBattleCatalog.battle.moves` 가운데 아직 목록에 없는 것의 `gameMove`다. `1...151` 필터는 `KantoSpecies.species(dexNumber:) != nil`로 바꾼다.
- [x] **Step 4:** 새 기술 32개의 설명을 `MoveInformation`에 더한다. 같은 고정 커밋의 PokeAPI `move_flavor_text.csv` 한국어에서 기존 항목과 같은 방식으로 고른다(`scripts/import-move-descriptions.py` 참고). 위력·명중·PP는 앱의 4세대 값(`LocalBattleCatalog`)이다. 설명의 내용이 4세대 동작과 다르면 4세대 동작으로 고쳐 쓰고 보고서에 적는다.
- [x] **Step 5:** 151을 단언하던 테스트를 251로 고친다. 실패가 실제 문제를 알리는 것이면 테스트를 고치지 말고 원인을 고친다. PetDomain 전체 통과를 확인한다.

### Task 2: 계보, 하트비늘, 합법성, 교환 호환, 저장 버전

**Files:**
- Modify: `PokemonLegality.swift`, `MoveRelearner.swift`, `LocalBattleCatalog.swift`(주석), `TradeExchange.swift`, `LocalGameSaveStore.swift`, `localization-en.json`, Presentation의 `TradeCenter.swift`, `HGSSTradeScreen.swift:259`
- Test: `PokemonLegalityTests.swift`, `HeartScaleTests.swift`, `TradeExchangeTests.swift`, `LocalGameSaveStoreTests.swift`, `PokemonStorageTests.swift`, `LocalSaveSealingTests.swift`, `HGSSTradeNoticeLayoutTests.swift`

**Interfaces:**
- Consumes: Task 1의 251종 카탈로그.
- Produces: `PokemonLegality.lineage(of:through:)`(`through lastDex: Int = 251`), `PokemonLegality.verified(_:through:)`(같은 기본값), `GamePokemon.isReadableByKantoApps: Bool`, `TrainerGame.holdsJohtoData: Bool`, `TradeSession.peerAcceptsJohto: Bool`, `tradeRejection(giving:receiving:peerAcceptsVoltTackle:peerAcceptsJohto:)`, `TradeMessage.request/accept`의 `acceptsJohto: Bool?`.

- [x] **Step 1: 실패하는 테스트 쓰기.**

```swift
@Test func lineageFollowsEveryEarlierStage() {
    let expected: [Int: Set<Int>] = [154: [152, 153, 154], 212: [123, 212], 197: [133, 197], 242: [113, 242],
        26: [172, 25, 26], 36: [173, 35, 36], 40: [174, 39, 40], 106: [236, 106], 237: [236, 237], 124: [238, 124],
        125: [239, 125], 126: [240, 126], 169: [41, 42, 169], 186: [60, 61, 186], 230: [116, 117, 230]]
    for (dex, stages) in expected { #expect(PokemonLegality.lineage(of: dex) == stages) }
    #expect(PokemonLegality.lineage(of: 26, through: 151) == [25, 26])
}
@Test func heartScalesListBabyMoves() { }        // 라이츄 Lv.30의 목록에 애교부리기 204와 천사의키스 186이 있음
@Test func everyRelearnableMoveIsLegal() { }     // 251종, Lv.100: relearnableMoves 하나씩 배운 개체가 모두 followsGameRules
@Test func olderAppsOnlyGetWhatTheyCanRead() {   // peerAcceptsJohto: false
    // 치코리타 → .peerNeedsUpdate / 애교부리기를 떠올린 피카츄 → .peerNeedsUpdate / 보통 피카츄 → nil
    // learning.species가 172인 피카츄 → .peerNeedsUpdate
    // peerAcceptsJohto: true면 셋 다 nil
}
@Test func olderTradeMessagesStillDecode() { }   // acceptsJohto가 없는 JSON → nil, 세션의 peerAcceptsJohto == false
@Test func onlySavesWithJohtoDataUseVersionThree() {
    // 빈 게임과 1세대 게임 → 2.
    // 치코리타가 각각 파티, PC, pendingCapturedPokemon, pendingEncounter, battle.wild, unsettledTrade.given에만 있을 때 → 3
    // caughtSpecies에 152만 있을 때, 피카츄가 새 기술(204)을 알 때 → 3
    // 버전 3은 저장하고 다시 열어도 같음. 버전 4는 unsupportedVersion(4)
}
```

- [x] **Step 2:** 실패를 확인한다.
- [x] **Step 3: 계보.** `lineage`는 `LocalBattleCatalog.stats`의 `evolvesFrom`만 따라가고 `lastDex`를 넘는 부모는 넣지 않는다. `verified`는 `through`를 종 확인, 계보, 레벨업·기술머신 기술, `learning.species` 확인에 모두 쓴다. `isReadableByKantoApps`는 `verified(self, through: 151) != nil`이다. 하트비늘은 `lineage(of: dex)`를 그대로 부른다.
- [x] **Step 4: 교환.** `acceptsVoltTackle`과 같은 자리에 `acceptsJohto`를 더하고 이 앱은 항상 `true`를 보낸다. 안내는 볼트태클과 한 문장으로 합친다: `상대가 앱을 업데이트하면\n이 포켓몬을 받을 수 있어요.` / `The other app must be updated\nto receive this Pokémon.` 화면의 흐리게 표시(`HGSSTradeScreen:259`)도 같은 조건을 쓴다.
- [x] **Step 5: 저장.** `Snapshot.currentVersion = 3`, `Snapshot.init`은 `game.holdsJohtoData ? 3 : 2`. `holdsJohtoData`는 `isLegal`이 모으는 포켓몬 전부와 `unsettledTrade`의 두 포켓몬 중 하나라도 이전 앱이 모르는 종이나 새 기술을 가졌는지, 또는 `caughtSpecies`·`recentWildSpecies`에 152 이상이 있는지로 정한다. 버전 1을 옮기는 경로는 그대로 둔다.
- [x] **Step 6:** 볼트태클 문구와 버전 3을 단언하던 기존 테스트를 고치고 PetDomain 전체와 `HGSSTradeNoticeLayoutTests`를 통과시킨다.

### Task 3: 기존 핸들러로 되는 기술 17개

**Files:**
- Modify: `scripts/extend-johto-catalog.py`(핸들러 표), `local-battle-v1.json`(스크립트로 다시 생성), `LocalCombat.swift`, `LocalAdvancedControlEffects.swift`, `LocalAdvancedSupportEffects.swift`, `LocalAdvancedDamageEffects.swift`
- Create: `Tests/JohtoMoveEffectsTests.swift`

**Interfaces:**
- Consumes: Task 1의 카탈로그.
- Produces: 아래 17개가 `LocalCombat.executable`에서 `true`. JSON의 `supported`도 `true`.

| 핸들러 | 기술 | 이미 있는 같은 기술 |
| --- | --- | --- |
| `damage` | 에어로블라스트 177, 대포무노포 190, 강철날개 211, 성스러운불꽃 221, 브레이브버드 413, 야습 425, 괴상한바람 466 | 불꽃세례 계열 172(사용자 얼음 해제), 원시의힘 246, 이판사판태클 |
| `stage` | 목화포자 178, 애교부리기 204, 멀리짖음 336 | 울음소리, 칼춤 |
| `ailment` | 천사의키스 186, 풀피리 320 | 이상한빛, 노래하기(방음 포함) |
| `heal` | 우유마시기 208, 아침햇살 234 | HP회복 105, 광합성 235(날씨) |
| `advanced-control` | 거미집 169 | 검은눈빛 212 |
| `advanced-support` | 치료방울 215 | 아로마테라피 312. 치료방울은 소리 기술이므로 방음 처리를 소스에서 확인한다 |
| `advanced-damage` | 분화 284 | 위력 = 150 × 현재 HP/최대 HP, 최소 1 |

- [x] **Step 1: 실패하는 테스트 쓰기.** 기술마다 최소 하나씩, 정해진 값으로 확인한다: 애교부리기는 공격 −2, 목화포자는 스피드 −2, 멀리짖음은 자신 공격 +1, 브레이브버드 반동은 준 피해의 1/3이고 돌머리면 0, 아침햇살은 맑음 2/3·보통 1/2·그 밖의 날씨 1/4, 분화는 HP 절반에서 위력 75, 성스러운불꽃은 얼어 있는 사용자를 녹임, 거미집은 교체를 막음, 치료방울은 파티 전체를 고치고 방음 포켓몬은 소스대로.
- [x] **Step 2:** 실패를 확인한다.
- [x] **Step 3:** 스크립트의 핸들러 표를 바꿔 JSON을 다시 만든다. `#1~387` 기술과 1~151종 값이 그대로인지 `extend-johto-catalog.py --check`와 `git diff`로 확인한다. `LocalCombat.swift:604`의 자신 대상 목록처럼 기술 ID를 나열한 곳(`moveIDs`, `uncallable`, 잠꼬대 제외, `thaw`, 소리, 접촉)을 `grep`으로 모두 찾아 해당하는 ID를 더한다.
- [x] **Step 4:** PetDomain 전체를 통과시킨다.

### Task 4: 공격 계열 새 규칙 8개

**Files:**
- Modify: `LocalAdvancedDamageEffects.swift`, `LocalCombat.swift`, `TrainerGame+LocalBattleTurn.swift`, `TrainerGame+LocalBattleCommand.swift`, `LinkBattleEngine.swift`(유턴에 필요할 때만), `extend-johto-catalog.py`, `local-battle-v1.json`, `localization-en.json`
- Test: `JohtoMoveEffectsTests.swift`, `LinkBattleEngineTests.swift`

**Interfaces:**
- Produces: 아래 8개가 실행 가능. `pendingPlayerSwitch`·`pendingOpponentSwitch`의 새 값 `"u-turn"`.

| 기술 | 규칙 | 소스 |
| --- | --- | --- |
| 참기 117 | 두 턴 참은 뒤 받은 피해의 2배. 참는 동안 다른 기술을 고를 수 없고 받은 피해가 없으면 실패 | `effect_script_0026`과 참기 서브스크립트 |
| 사이코웨이브 149 | 레벨 기준 무작위 피해, 타입 무효만 적용 | `0088` |
| 트리플킥 167 | 최대 3번, 위력 10·20·30, 매번 명중 판정 | `0104` |
| 프레젠트 217 | 0~255 난수: 102 미만 위력 40, 178 미만 80, 204 미만 120, 나머지는 상대 HP를 최대의 1/4 회복 | `battle_command.c:3537` |
| 잠재파워 237 | 위력 = 비트합 × 40/63 + 30, 타입 = 비트합 × 15/63 + 1(미스터리 타입 9는 건너뜀). 비트 순서는 HP, 공격, 방어, **스피드, 특공, 특방**이고 앱의 `ivs`는 HP, 공격, 방어, 특공, 특방, 스피드다 | `3674` |
| 집단구타 251 | 쓰러지지 않고 상태 이상이 없는 파티원마다 한 번(사용자는 항상). 피해 = 그 종의 공격 종족값 × 위력 × (레벨 × 2/5 + 2)/상대 방어 종족값/50 + 2, 급소와 난수 적용, 타입 상성·자속 없음. 야생 포켓몬은 혼자 | `3760` |
| 웨더볼 311 | 날씨가 있으면 위력 2배와 물·바위·불꽃·얼음 타입. 날씨부정이 있으면 노말 50 | `4188` |
| 유턴 369 | 맞힌 뒤 살아 있는 동료가 있으면 교체한다. 능력 변화는 넘기지 않는다. 동료가 없거나 야생 포켓몬이면 공격만 한다 | `0228`과 유턴 서브스크립트 |

- [x] **Step 1: 실패하는 테스트 쓰기.** 잠재파워: 개체값 모두 31이면 악 70, 모두 30이면 격투 70, 모두 0이면 격투 30. 프레젠트: 난수 네 구간. 집단구타: 3마리 중 하나가 독이면 2번. 유턴: 파티가 남으면 교체 대기와 능력 변화 초기화, 마지막 한 마리면 그대로 진행, 상대를 쓰러뜨려도 배틀이 끝까지 진행, 근처 대전에서 양쪽 결과 일치. 참기: 저장했다 다시 열어도 이어짐.
- [x] **Step 2:** 실패를 확인한다.
- [x] **Step 3: 구현.** 집단구타에 필요한 파티 정보는 `party-status`처럼 턴 시작 전에 배틀 상태에 넣는다(`beat-up-<n>` = 전국도감 번호 × 1000 + 레벨, 파티 순서). 유턴은 배턴터치의 교체 흐름을 쓰되 넘겨주는 상태만 일반 교체와 같게 한다.
- [x] **Step 4:** PetDomain 전체를 통과시킨다. (2026-12-17, 772개 통과)

Task 4에서 확인하거나 정한 것:

- 참기는 4세대에서 우선도 +1이다(카탈로그 값). 시작 턴에 받은 피해 저장값을 0으로 두고, 둘째 턴은 "참고 있다", 셋째 턴에 받은 피해의 2배를 준다. 사용 문구 대신 이 문구가 나온다(`BATTLE_STATUS_NO_ATTACK_MESSAGE`). 잠듦·풀죽음·마비·혼란 자해처럼 행동하지 못하면 참기가 끝난다(`UnlockMoveChoice`를 부르는 `subscript_0015/0018/0027/0032/0039` 등). 받은 피해가 없으면 실패한다. 고스트에게는 효과가 없다.
- 참기·사이코웨이브는 급소가 나지 않는다(`CalcCrit`가 없음). 집단구타는 급소 판정을 한 번만 하고 모든 타격에 쓴다.
- 집단구타의 타격 문구는 `msg_0197_00481`처럼 "{이름}의 공격!"이다. 사용자 말고 다른 파티원은 별명 대신 종 이름으로 나온다(배틀 상태에 도감 번호와 레벨만 넣기 때문). 상대 트레이너의 순서는 지금 나온 포켓몬 다음에 남은 포켓몬 순서다. "N번 맞았다" 문구는 없다(`BATTLE_STATUS_MULTI_HIT_IGNORE_MESSAGE`).
- 원작에 없는 앱의 선택: 손가락흔들기 등 다른 기술이 부른 참기는 잠글 기술 칸이 없어서 실패한다.
- 원작에 없는 앱의 선택: 유턴으로 돌아갈 때 원작은 "{포켓몬}은 {트레이너 이름}에게 돌아갔다!"인데 앱에는 플레이어 이름이 없어서 "트레이너에게"로 쓴다. 바톤터치처럼 파티 목록을 먼저 열고, 고른 뒤에 돌아가는 연출과 문구가 나온다. 유턴 교체에는 추격(`BATTLE_SUBSCRIPT_PURSUIT`)이 적용되지 않는다.
- 남은 차이: 기존 고정 피해 기술(지구던지기, 나이트헤드 등)은 앱에서 급소 문구가 나올 수 있다. 원작은 이 기술들에 `CalcCrit`를 쓰지 않는다. 이번 작업 범위 밖이라 고치지 않았다.

### Task 5: 상태 계열 새 규칙 7개와 스케치 합법성

**Files:**
- Modify: `LocalAdvancedSupportEffects.swift`, `LocalAdvancedControlEffects.swift`, `LocalCombat.swift`, `LocalMoveEffects.swift`, `PokemonLegality.swift`, `extend-johto-catalog.py`, `local-battle-v1.json`, `localization-en.json`
- Test: `JohtoMoveEffectsTests.swift`, `PokemonLegalityTests.swift`

**Interfaces:**
- Consumes: Task 2의 `verified(_:through:)`.
- Produces: 아래 7개가 실행 가능. 이것으로 `LocalMoveCatalog.data.moves`의 모든 기술이 실행 가능하다. `PokemonLegality.sketchable: Set<Int>`.

| 기술 | 규칙 | 소스 |
| --- | --- | --- |
| 스케치 166 | 상대가 마지막에 쓴 기술로 스케치 칸을 영구히 바꾼다. PP는 그 기술의 기본값, PP업 0. 변신 중이거나, 마지막 기술이 없음·발버둥·스케치·수다이거나, 이미 아는 기술이면 실패 | `battle_command.c:2924` |
| 아픔나누기 220 | 두 HP의 평균으로 맞춘다. 대타출동이면 실패 | `0091` |
| 희망사항 273 | 다음 턴 끝에 그 자리의 포켓몬이 최대 HP 절반 회복. 이미 걸려 있으면 실패. 교체해도 남는다(`sideKeys`) | `3893`, `battle_controller_player.c:984` |
| 금제 373 | 5턴 동안 도구 효과와 사용을 막는다. 기존 `embargo` 확인 지점을 쓴다 | `0232` |
| 사이코시프트 375 | 자신의 상태 이상을 상대에게 옮긴다. 상대가 걸릴 수 없으면 실패 | `0234` |
| 회복봉인 377 | 5턴 동안 회복 기술과 회복 효과를 막는다. 막는 기술 목록은 소스를 따른다 | `0236`, `overlay_12_0224E4FC.c:2939` |
| 파워트릭 379 | 자신의 공격과 방어 실수치를 바꾼다. 다시 쓰면 되돌린다. 배턴터치로 넘어간다 | `0238` |

- [x] **Step 1: 실패하는 테스트 쓰기.** 표의 성공과 실패 조건마다 하나씩. 추가로: 몸통박치기를 스케치한 루브도는 배틀 뒤에도 그 기술을 알고 `followsGameRules`가 참, 발버둥을 가진 루브도와 몸통박치기를 가질 수 없는 다른 종은 거짓, `everyCatalogMoveIsExecutable`.
- [x] **Step 2:** 실패를 확인한다. (구현과 함께 썼다. 처음 전체 실행에서 금제·회복봉인 종료 턴 계산을 잘못한 테스트가 실패해 고쳤다.)
- [x] **Step 3: 구현.** `sketchable`은 카탈로그의 모든 기술 ID에서 165, 166, 448을 뺀 집합이고 #235에만 더한다.
- [x] **Step 4:** `JohtoDataTests.newMovesAndAbilitiesWaitForStageTwo`의 기술 부분을 "모두 실행 가능"으로 바꾸고 PetDomain 전체를 통과시킨다. (`everyCatalogMoveIsExecutableAndAbilitiesWaitForStageTwo`, 2026-12-17, 781개 통과)

Task 5에서 확인하거나 정한 것:

- 스케치는 상대의 `last-used-move`(교체하면 지워짐)를 쓴다. 기술 칸은 배틀 뒤에도 남고, PP는 그 기술의 기본 최대치다. 변신 중이거나 마지막 기술이 없음·발버둥·스케치·수다이거나 이미 아는 기술이면 실패한다.
- 아픔나누기·스케치·금제·사이코시프트·회복봉인은 대타출동에 막힌다. 원작은 "그러나 실패했다"이지만 앱의 기존 공통 처리대로 "분신이 공격을 막았다!"가 나온다.
- 희망사항은 턴 끝 처리 맨 앞(날씨 앞, `UFC_STATE_WISH`)에서 그 자리의 포켓몬을 최대 HP의 절반만큼 회복한다. 원작에 없는 앱의 선택: 원작 문구는 "{쓴 포켓몬}의 희망사항이 이루어졌다!"이지만 교체 뒤에는 쓴 포켓몬 이름을 알 수 없어서 이름 없이 "희망사항이 이루어졌다!"로 쓴다.
- 회복봉인이 이미 걸려 있으면 원작 `msg_0197_01235`처럼 "{대상}에게는 통하지 않았다!"가 나온다. 금제·회복봉인은 5턴 뒤 턴 끝에 해제 문구가 나온다.
- 사이코시프트는 기존 상태이상 판정(`LocalStatusEffect.rejection`)을 그대로 쓴다. 맹독은 맹독으로 옮기고 카운터는 처음부터 센다. 잠듦은 새로 2~5턴을 정한다.
- 파워트릭은 실수치를 임시 배틀 모습(`beginTemporaryBattleForm`)에서 바꿔 교체나 배틀이 끝나면 원래대로 돌아간다. 바톤터치로 받은 포켓몬도 자기 공격과 방어를 바꾼다.
- 한국어 문구는 원작 한국어판 텍스트가 없어 의미를 옮긴 것이다.
- 남은 차이: 다른 기술이 부른 기술(손가락흔들기 등)을 스케치하면 원작은 불려 나온 기술을 베끼지만, 앱은 `last-used-move`에 저장된 기술을 베낀다. 이번에 확인하지 않았다.

### Task 6: 특성 14개

**Files:**
- Modify: `LocalAbilityEffects.swift`, `LocalAbilityLifecycle.swift`, `LocalCombat.swift`, `LocalMoveEffects.swift`, `LocalAdvancedDamageEffects.swift`, `extend-johto-catalog.py`, `local-abilities-v1.json`, `localization-en.json`
- Create: `Tests/JohtoAbilityTests.swift`

**Interfaces:**
- Produces: 14개가 `LocalAbilityEffects.supported`에 있다. 카탈로그의 89개 특성이 모두 지원된다.

| 특성 | 규칙 |
| --- | --- |
| 가속 3 | 턴 끝에 스피드 +1. 나온 턴의 처리는 소스를 따른다 |
| 흡반 21 | 날려버리기·울부짖기로 교체되지 않는다(`LocalAdvancedControlEffects:18`에 있음, 확인) |
| 그림자밟기 23 | 상대가 교체·도망할 수 없다. 서로 그림자밟기면 막지 않는다(`LocalAbilityLifecycle.trapped`에 있음, 확인) |
| 천하장사 37 | 물리 공격 2배 |
| 마그마의무장 40 | 얼지 않는다 |
| 모래날림 45 | 나오면 끝나지 않는 모래바람(`BattleWeatherState.permanent`). 이미 모래바람이면 아무 일도 없다 |
| 의욕 55 | 물리 공격 1.5배, 물리 기술 명중 0.8배 |
| 불굴의마음 80 | 풀이 죽으면 스피드 +1 |
| 눈숨기 81 | 싸라기눈에서 상대 명중 0.8배, 싸라기눈 피해 없음 |
| 먹보 82 | HP 1/4에 먹는 열매를 1/2에 먹는다 |
| 선파워 94 | 맑음에서 특수공격 1.5배, 턴 끝에 최대 HP 1/8 감소 |
| 속보 95 | 상태 이상이면 스피드 1.5배, 마비로 느려지지 않는다 |
| 대운 105 | 급소 단계 +1(`LocalAdvancedDamageEffects:31`에 있음, 확인) |
| 통찰 119 | 나올 때 상대가 지닌 도구를 알린다. 도구가 없으면 아무 일도 없다 |

- [x] **Step 1: 실패하는 테스트 쓰기.** 특성마다 켜진 경우와 꺼진 경우를 하나씩. 추가로: 모래날림끼리 마주하면 안내가 한 번, 교체로 다시 나와도 이미 모래바람이면 안내 없음, 틀깨기는 눈숨기를 무시, 속보와 마비가 함께면 1.5배. 나올 때의 특성 순서(`TryAbilityOnEntry`: 날씨, 트레이스, 위협, 다운로드, 예지몽, 통찰 등)는 소스의 순서를 따른다.
- [x] **Step 2:** 실패를 확인한다. (구현과 함께 썼다. 실패를 먼저 확인하지는 않았다.)
- [x] **Step 3: 구현.** 스피드는 두 곳(`LocalCombat.speed`와 `effectiveSpeed`)에서 계산하므로 마비 감소를 함께 고친다.
- [x] **Step 4:** PetDomain 전체를 통과시킨다. (2026-12-17, 797개 통과, `JohtoAbilityTests` 16개)

Task 6에서 확인하거나 정한 것:

- 모래날림은 표의 "이미 모래바람이면 아무 일도 없다"와 다르다. 원작은 끝나지 않는 모래바람일 때만 건너뛰고(`FIELD_CONDITION_SANDSTORM_PERMANENT`), 기술로 일으킨 모래바람이면 끝나지 않는 모래바람으로 바꾸며 안내를 낸다. 원작을 따랐다. 날씨 애니메이션(`BATTLE_ANIMATION_WEATHER_SAND`)은 재생하지 않는다.
- 등장 특성 순서는 `TryAbilityOnEntry`의 트레이스, 날씨, 위협, 다운로드, (앤티시페이션), 예지몽, 통찰, (슬로스타트), 틀깨기, 프레셔다.
- 가속은 원작의 `fakeOutCount` 조건을 `settled` 키로 옮겼다. 턴 끝마다 켜지고 교체하면 사라진다. 배틀 첫 턴과 턴 중에 교체해 들어온 턴에는 오르지 않는다. 기절 뒤 턴 사이에 들어온 포켓몬은 다음 턴 끝에 오른다(`BattleControllerPlayer_TurnEnd`가 교체를 `totalTurns++`보다 먼저 한다).
- 가속·불굴의마음 문구는 "{포켓몬}의 {특성}으로 {능력}이 올라갔다!"로 썼다. 능력 변화 연출과 함께 나온다.
- 먹보는 HP 1/4에 먹는 열매(핀치 열매)에만 영향을 준다. 앱에는 그런 열매가 없어서 지금은 효과가 보이지 않는다. 오랭·자뭉열매는 원작도 먹보와 관계없이 1/2에 먹는다.
- 마그마의무장은 얼음 상태가 되지 않게만 했다. 특성을 바꿔 얼어 있는 상태에서 마그마의무장을 얻었을 때 녹는 처리(`ov12_0224E4FC.c:3720`)는 넣지 않았다.
- 선파워의 턴 끝 피해 문구는 원작 문구를 확인하지 못해 건조피부 문구 형식을 따랐다.
- 흡반, 그림자밟기, 대운은 이미 있던 처리를 테스트로 확인하고 지원 목록에만 넣었다.
### Task 7: 화면 확인, 문서, 전체 검증

**Files:**
- Modify: `docs/domain/local-single-player.md`, `docs/domain/local-move-support.md`(`scripts/audit-local-move-support.py`로 생성), `docs/domain/local-ability-support.md`, `docs/qa/2026-12-17-johto-assets.md`, 명세와 README의 상태 줄, 이 계획의 체크박스, Presentation 테스트(151 범위를 돌던 것)
- Modify(문제가 있을 때만): Presentation Sources

**Interfaces:**
- Consumes: Task 1~6의 결과.

- [x] **Step 1:** Presentation 테스트 가운데 `KantoSpecies.catalog`나 1~151을 도는 것을 251로 넓힌다. 이로치 그림, 배틀 앞뒤 그림, 미니 아이콘, 울음소리, 요약 화면의 긴 기술·특성 이름이 251종에서 넘치지 않는지 확인한다.
- [x] **Step 2:** 새 기술 32개의 배틀 재생이 원작 애니메이션 자료를 찾는지, 트리플킥·집단구타의 여러 번 맞는 재생과 유턴의 퇴장이 이어지는지 테스트한다.
- [x] **Step 3:** 분리된 번들 ID와 홈 폴더로 Debug 앱을 띄우고, 세이브 사본에 치코리타·피츄·루브도를 넣어 파티, 요약, 배틀 한 판, 하트비늘, 저장 뒤 재실행을 확인한다. 피츄의 정지 그림과 움직이는 앞모습이 함께 보일 때 어색한지 본다. 설치된 앱과 원본 세이브는 건드리지 않는다.
- [x] **Step 4:** PetDomain, PetPresentation, GameSyncClientTests, Debug 빌드, `extend-johto-catalog.py --check`, `python3 scripts/verify-doc-links.py`, `git diff --check`를 돌리고 결과를 QA 문서에 적는다. 실패가 남으면 그대로 적는다.

**확인한 것 (2026-12-17):** 결과는 [QA 문서](../qa/2026-12-17-johto-assets.md#2단계-마무리-확인)에 적었다.

- Step 1: 이로치·앞뒤 그림·미니 아이콘·울음소리·이름 넘침을 보는 Presentation 테스트는 이미 `KantoSpecies.catalog`(251종)를 돌아서 고칠 곳이 없었다. `make ui-check`는 UI 소스 변경이 없어 "해당 없음"이었다.
- Step 2: `JohtoMovePlaybackTests`가 32개 기술을 양쪽에서 원작 스크립트로 끝까지 재생한다. 트리플킥·집단구타의 여러 번 맞기와 유턴 교체는 Domain 테스트(`hitSteps`, `pendingPlayerSwitch`)로 확인했고, 화면에서 이어지는지는 따로 렌더 테스트를 쓰지 않았다.
- Step 3: 스케치 성공, 파워트릭·희망사항·아픔나누기·트리플킥·집단구타·유턴, 모래날림·가속도 실제 앱에서 확인했다.

## 이 단계에 넣지 않은 것

- 진화와 친밀도: 3단계. 2단계만 끝난 상태에서는 치코리타가 레벨 16이 되어도 진화하지 않는다.
- 출현표와 스타팅: 마지막에 켠다.
- 안농 글자 모습: 6단계. 그전까지 안농은 A 모습이다.
- 이 단계가 먼저 배포되면 1세대 포켓몬도 하트비늘로 아기 포켓몬의 기술을 떠올리고, 손가락흔들기가 새 기술을 부른다. 앱 업데이트 안내에 적는다.
