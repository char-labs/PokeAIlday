# 근처 Mac과 통신대전 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 같은 네트워크의 Mac끼리 서버 없이 싱글배틀·플랫배틀 × 3vs3·6vs6·자유로 대전하고, 상대 트레이너 UUID별 승·패·무를 세이브에 남긴다.

**Architecture:** 대전은 세이브와 분리된 **임시 `TrainerGame`**(신청한 쪽 = 플레이어, 받은 쪽 = `GymChallenge` 상대) 위에서 기존 명령(`performLocalCommand`)으로 진행한다. 두 앱이 같은 시드·행동으로 같은 계산을 하고 매 턴 요약 해시를 대조한다. 받은 쪽은 이름 표기와 화면용 스냅숏만 자기 시점으로 뒤집는다. 연결은 `BonjourTradeLink`를 메시지 타입에 대해 일반화해 별도 Bonjour 서비스로 쓴다.

**Tech Stack:** Swift 6, SwiftUI, Network.framework, Swift Testing, Tuist/xcodebuild. 새 의존성 없음.

**Spec:** [docs/specs/2026-11-28-local-network-battle.md](../specs/2026-11-28-local-network-battle.md)

## Global Constraints

- 서버·분석 도구로 아무것도 보내지 않는다. 메시지에는 트레이너 이름·모습·ID, 앱 버전, 파티, 행동, 해시만 싣는다.
- 세이브에서 대전 때문에 바뀌는 값은 `linkBattleRecords`, `unconfirmedLinkBattles`, `recentLinkBattleIDs` 세 선택 필드뿐이다. 스키마 버전을 올리지 않는다. 대전 상태는 세이브의 `battle`에 넣지 않는다.
- 받은 파티는 `PokemonLegality.verified`로 다시 만든 개체만 쓴다. 자기 파티도 같은 검증을 거친다. 플랫 레벨 조정은 검증 **뒤**에 한다.
- 플랫배틀: Lv.50 초과 개체만 Lv.50 경험치로 낮추고 능력치를 다시 계산한다. 기술은 그대로 둔다(`battle_setup.c` 351~356행).
- 대전 복사본은 HP·PP 최대, 상태이상·혼란·배틀 임시 상태 없음. 경험치·돈·노력치·픽업·진화·기술 학습·도감 기록 없음. 가방·포획·도망 불가(도망 자리는 기권).
- 인원 규칙: 3vs3 = 각자 정확히 3, 6vs6 = 각자 정확히 6, 자유 = 각자 1~6(양쪽 수가 달라도 됨). 참가 포켓몬은 원작 ENTER 화면에서 고르고, 양쪽이 `ready`를 보낸 뒤에야 `party`를 보낸다(고르는 동안 상대 파티 비공개).
- 기권 = 패배. 끊김·해시 어긋남 = 무효(기록 없음). 양쪽 동시 전멸 = 무승부(승패에 세지 않음). 턴 제한 시간 없음.
- 같은 앱 버전+빌드끼리만 대전한다. 버전은 Bonjour TXT 키 `v`와 신청·수락 메시지에 싣는다.
- Bonjour 서비스 `_pokeailday-battle._tcp`. keepalive·연결 10초·신청 60초는 교환 값을 그대로 쓴다.
- 최근 대전 ID 16개(`recentLinkBattleIDs`). 16개에서 밀려난 대전을 물으면 "기록함"으로 답한다.
- 문구는 원작 문자열(스펙 "원작 근거" 표)을 따르고 한국어는 Bulbapedia 4세대 표기와 대조한다. 모든 새 `L10n.t` 키는 `localization-en.json`에 영어를 넣는다.
- 원작 그림은 고정 커밋 `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`에서 추출하고 `ASSET_SOURCES.md`에 출처·해시를 적는다. 디자인 시스템 부품·토큰만 쓰고 SF Symbols·둥근 모서리·시스템 목록을 쓰지 않는다.
- 하네스 규칙: `trade-and-save.md`, `game-rules.md`, `hgss-ui-layout.md`, `presentation-tests.md`, `localization.md`, `ux-writing.md`(`.claude/rules/` 또는 `.agents/rules/`에 있으면 읽는다).

## Review Focus

1. **Dictionary 순회 순서:** 같은 시드·행동이면 *다른 프로세스*(다른 Mac)에서도 같은 해시가 나와야 한다. 한 프로세스 안에서는 순회 순서가 같아 테스트로 잡히지 않는다 → Task 3 `theDigestHasNoUnsortedCollections`로 해시 입력을 고정하고, Task 4 구현 때 엔진 안에서 `Conditions`·`Stages`·`SleepTurns` 같은 `Dictionary`를 순회하는 곳을 찾아, 순회 순서가 난수 소비나 결과 순서를 정하면 정렬한다. Task 13 실제 앱 확인(두 프로세스)이 마지막 확인이다.
2. **엇갈린 메시지:** 이쪽이 기권을 보내는 순간 상대의 마지막 행동이 도착하는 경우, 기대: 기권이 이긴다(먼저 보낸 쪽 기준이 아니라, 결과 해시가 맞기 전의 기권은 항상 기권) → Task 6 테스트 `forfeitCrossingTheLastActionStillCountsAsForfeit`.
3. **같은 이름·다른 ID:** 이름이 같은 두 상대의 전적이 섞이면 안 된다 → Task 1 테스트 `recordsAreKeptPerTrainerIDNotName`.
4. **패널을 닫은 채 대전 끝:** 결과 저장과 알림이 패널 없이도 일어나야 하고, 다시 열면 결과가 보인 대전 목록이어야 한다 → Task 10 테스트 `resultIsSavedWhileThePanelIsClosed`.
5. **저장 실패:** 결과 저장이 실패하면 `recorded`를 보내지 않는다(상대가 정산으로 1건을 뺀다) → Task 6 테스트 `aFailedSaveSendsNoRecorded`.

---

### Task 1: 전적 저장 (PetDomain)

**Files:**
- Create: `apps/macos/Projects/Domains/Pet/Domain/Sources/LinkBattleRecord.swift`
- Modify: `apps/macos/Projects/Domains/Pet/Domain/Sources/TrainerGame.swift`(저장 프로퍼티), `TrainerGame+Codec.swift:18,39-40,118-119`, `LocalGameSaveStore.swift:117-118`(검증)
- Test: `apps/macos/Projects/Domains/Pet/Domain/Tests/LinkBattleRecordTests.swift`, `LocalSaveCompatibilityTests.swift`

**Interfaces:**
- Produces:
  - `public enum LinkBattleOutcome: String, Codable, Sendable { case win, loss, draw }`
  - `public struct LinkBattleRecord: Codable, Equatable, Sendable { var name: String; var wins, losses, draws: Int; var lastBattleAt: Date }`
  - `public struct UnconfirmedLinkBattle: Codable, Equatable, Sendable { let id: UUID; let peer: UUID; let outcome: LinkBattleOutcome }`
  - `TrainerGame.linkBattleRecords: [UUID: LinkBattleRecord]`, `unconfirmedLinkBattles: [UnconfirmedLinkBattle]`, `recentLinkBattleIDs: [UUID]`, `static let linkBattleHistoryLimit = 16`
  - `mutating func recordLinkBattle(id: UUID, peer: TradeTrainer, outcome: LinkBattleOutcome, at: Date) -> Bool` — 이미 `recentLinkBattleIDs`에 있으면 `false`, 아니면 더하고 확인 전 목록에도 넣는다.
  - `mutating func confirmLinkBattle(_ id: UUID)`, `mutating func retractLinkBattle(_ id: UUID)`(1건을 빼고 확인 전에서 지운다), `func hasRecordedLinkBattle(_ id: UUID) -> Bool`(16개에 없으면 `true`)
  - `var linkBattleTotals: (wins: Int, losses: Int, draws: Int)`

- [ ] **Step 1: 실패하는 테스트 작성** — `LinkBattleRecordTests`:
  - `recordingTheSameBattleTwiceCountsOnce`: 같은 ID 두 번 → 두 번째 `false`, wins == 1
  - `recordsAreKeptPerTrainerIDNotName`: 이름 "Gold"인 두 UUID → 키 2개, 각 1승
  - `retractRemovesOneResultAndTheUnconfirmedMark`: 패 기록 → retract → losses == 0, `unconfirmedLinkBattles` 비어 있음
  - `historyKeepsSixteenAndAnswersRecordedForOlder`: 17건 기록 → `recentLinkBattleIDs.count == 16`, 첫 ID에 `hasRecordedLinkBattle == true`
  - `totalsSumAllTrainersAndDrawsAreSeparate`
  - `LocalSaveCompatibilityTests`에 `aSaveWithoutLinkBattleFieldsOpensUnchanged`: 기존 픽스처를 읽어 세 필드가 비어 있고 다시 쓴 JSON에 키가 없음.
- [ ] **Step 2: 실패 확인** — `cd apps/macos && xcodebuild -workspace PokeAIlday.xcworkspace -scheme PetDomain -destination 'platform=macOS' -only-testing:PetDomainTests/LinkBattleRecordTests test` → 컴파일 실패
- [ ] **Step 3: 구현** — 필드는 `decodeIfPresent`/빈 값이면 인코딩 생략(교환 필드와 같은 방식). `LocalGameSaveStore` 검증에 `recentLinkBattleIDs.count <= 16`, 음수 카운트 거부를 더한다.
- [ ] **Step 4: 통과 확인** — 위 명령 + `-only-testing:PetDomainTests/LocalSaveCompatibilityTests` → PASS
- [ ] **Step 5: Commit** — `feat(macos): keep nearby battle records per trainer`

### Task 2: 대전 규칙과 대전용 파티 (PetDomain)

**Files:**
- Create: `apps/macos/Projects/Domains/Pet/Domain/Sources/LinkBattleRules.swift`
- Test: `apps/macos/Projects/Domains/Pet/Domain/Tests/LinkBattleRulesTests.swift`

**Interfaces:**
- Produces:
  - `public enum LinkBattleRule: String, Codable, Sendable { case single, flat }`
  - `public enum LinkBattleSize: String, Codable, Sendable { case three, six, free; func allowsEntry(count: Int) -> Bool; func allowsParty(count: Int) -> Bool }` — three: 엔트리 == 3, 파티 >= 3. six: 엔트리 == 6, 파티 == 6. free: 엔트리 1...6, 파티 >= 1.
  - `public enum LinkBattleParty { static func prepared(_ party: [GamePokemon], rule: LinkBattleRule) -> [GamePokemon]? }` — 각 개체 `PokemonLegality.verified` → 하나라도 `nil`이면 `nil`. 통과한 개체의 HP·PP 최대, 상태·혼란·배틀 임시 상태 제거, `flat`이면 Lv.50 초과만 Lv.50 경험치로 바꾸고 능력치 재계산. 파티가 비면 `nil`.
  - `public enum LinkBattleBlocker: Equatable, Sendable { case localAdventureRequired, noTrainerCard, battleInProgress, capturePending, evolutionPending, nicknamePending, learningPending; var message: String }` — `TradeRejection`과 같은 구성이지만 문구는 "대전"으로 쓴다(예: "배틀 중이에요.\n배틀을 마친 뒤 대전해 주세요."). `TrainerGame.linkBattleBlocker: LinkBattleBlocker?`

- [ ] **Step 1: 실패하는 테스트 작성** — `LinkBattleRulesTests`:
  - `sizeRulesCountExactlyOrFreely`: three는 3만, six는 6만, free는 1~6 허용, 0·7 거부
  - `aShortPartyCannotUseTheSize`: 파티 2마리 → three·six `allowsParty == false`, free `true`
  - `blockersMatchTradesButSpeakOfBattle`: 진행 중 배틀·포획 정리·진화 대기 각각 해당 `LinkBattleBlocker`, 야생 출현만 있으면 `nil`
  - `preparedCopiesAreFullyHealed`: HP 1·PP 0·독 상태 개체 → hp == maxHP, 모든 pp == maxPP, status nil
  - `flatLowersOnlyAboveFifty`: Lv.60 → 50, Lv.30 → 30
  - `flatKeepsAMoveLearnedAfterFifty`: Lv.55에 배운 기술을 가진 Lv.60 개체 → 준비 결과의 기술 목록이 원본과 같다(검증 뒤 낮추기 때문에 `nil`이 아니다)
  - `anIllegalPokemonRejectsTheWholeParty`
  - `preparingTwiceGivesTheSameParty`: 같은 입력 두 번 → `==`
  - `theSaveIsNotChanged`: 원본 배열을 준비 전후 비교
- [ ] **Step 2: 실패 확인** — `-only-testing:PetDomainTests/LinkBattleRulesTests` → 컴파일 실패
- [ ] **Step 3: 구현** — 레벨 변경은 기존 레벨·경험치 계산 함수(`BattleExperience*`/`LocalBattleLevelUp` 쪽 경험치 곡선)를 쓴다. 새 곡선을 만들지 않는다.
- [ ] **Step 4: 통과 확인** — PASS
- [ ] **Step 5: Commit** — `feat(macos): add nearby battle level and party-size rules`

### Task 3: 대전 엔진 골격과 결정성 확인 (PetDomain) — 가장 먼저 위험을 확인한다

**Files:**
- Create: `apps/macos/Projects/Domains/Pet/Domain/Sources/LinkBattleEngine.swift`, `LinkBattleDigest.swift`
- Modify: `BattleState.swift`(선택 필드 `link: LinkBattleContext?`), `TrainerGame+LocalBattleCommand.swift:4-28`(`beginTrainerBattle`을 통신대전에서도 호출할 수 있게 `internal` 진입점 추가)
- Test: `apps/macos/Projects/Domains/Pet/Domain/Tests/LinkBattleEngineTests.swift`

**Interfaces:**
- Consumes: `LinkBattleParty.prepared`, `LinkBattleRule`
- Produces:
  - `public struct LinkBattleContext: Codable, Equatable, Sendable { let battleID: UUID; let requester: UUID; let accepter: UUID; let rule: LinkBattleRule }`, `static let gymID = "link-battle"`(배지·상금·관장 대사가 이 값에서 꺼진다)
  - `public enum LinkBattleSide: String, Codable, Sendable { case requester, accepter }`
  - `public struct LinkBattleEngine { init(context: LinkBattleContext, requesterParty: [GamePokemon], accepterParty: [GamePokemon], seed: UInt64, viewer: LinkBattleSide); private(set) var game: TrainerGame; var digest: String }` — `game`은 세이브가 아닌 임시 `TrainerGame`(플레이어 = 신청 쪽 파티, `battle.gym.remainingOpponents` = 받은 쪽 파티).
  - `LinkBattleDigest.make(_ game: TrainerGame) -> String`: 양쪽 파티·`BattleState`(`log` 제외)를 인코딩하되 모든 `[UUID: …]`·`Set`을 키 정렬 배열로 바꾼 뒤 `.sortedKeys` JSON의 SHA-256 16진수.
  - 시드 결합: `seed = requesterHalf ^ accepterHalf`. 턴마다 엔진이 `performLocalCommand(..., now: Date(timeIntervalSince1970: 0), seed: derived)`로 부르며 `derived`는 `LocalBattleRandom(state: seed ^ UInt64(turn))`에서 꺼낸다.

- [ ] **Step 1: 실패하는 테스트 작성** — `LinkBattleEngineTests`:
  - `twoEnginesWithTheSameInputsAgree`: 같은 파티·시드로 두 엔진(하나는 `viewer: .requester`, 하나는 `.accepter`) 생성 → `digest` 같음
  - `theDigestIgnoresDisplayLanguage`: `L10n` 언어를 en/ko로 바꿔 만든 엔진 → 같은 digest
  - `theDigestHasNoUnsortedCollections`: 상대 수면 턴 등 `[UUID: Int]`가 채워진 상태 두 개를 삽입 순서만 다르게 만들어 → 같은 digest
  - `startingALinkBattleLeavesNoGymOrPrizeState`: `game.battle?.gym?.gymId == LinkBattleContext.gymID`, 시작 문구에 관장 이름 없음
- [ ] **Step 2: 실패 확인** — `-only-testing:PetDomainTests/LinkBattleEngineTests` → 컴파일 실패
- [ ] **Step 3: 구현** — 시작 문구는 원작 `msg_0197` 974 계열("{name}이(가) {pokemon}을(를) 내보냈다!")을 쓴다.
- [ ] **Step 4: 통과 확인** — PASS. 실패하면 엔진의 `Dictionary` 순회가 원인인지 먼저 찾고 정렬한다. 해결되지 않으면 작업을 멈추고 보고한다(방식 전제가 깨진다).
- [ ] **Step 5: Commit** — `feat(macos): run nearby battles on a scratch game with a shared digest`

### Task 4: 양쪽 행동과 턴 도중 선택 (PetDomain)

**Files:**
- Modify: `LinkBattleEngine.swift`, `LocalCombat.swift:46,118,180`(`chooseOpponentSlot` 대신 받은 칸), `TrainerGame+LocalBattleTurn.swift:200-264,365,385`(상대 교체·기절 교체·바톤터치 대기), `TrainerGame+LocalBattleCommand.swift:138-143`(도망·가방·포획 거부), `TrainerGame+LocalBattleTurn.swift:125-200,464-476`(경험치·픽업 건너뛰기)
- Test: `LinkBattleEngineTests.swift`

**Interfaces:**
- Produces:
  - `public enum BattleLinkAction: Codable, Equatable, Sendable { case move(slot: Int); case switchTo(UUID); case replacement(UUID) }`
  - `LinkBattleEngine.awaiting: Set<LinkBattleSide>` — 다음에 누가 골라야 하는지(턴 시작이면 둘, 턴 도중이면 해당 쪽).
  - `mutating func apply(_ action: BattleLinkAction, from side: LinkBattleSide) -> [LocalBattleStep]?` — 필요한 행동이 다 모이면 해결하고 단계를 돌려준다. 아직이면 `nil`. 잘못된 행동(없는 칸, 쓰러진 개체, 기다리지 않는 쪽)은 `nil`이고 상태를 바꾸지 않는다.
  - `var outcome: LinkBattleOutcome?`(신청 쪽 기준; 받은 쪽은 반대로 읽는다), `var step: Int`(같은 턴 안 선택 순번)

- [ ] **Step 1: 실패하는 테스트 작성**:
  - `aTurnResolvesOnlyAfterBothSidesChoose`
  - `theAccepterChoosesItsReplacementAfterFainting`: 받은 쪽 선두가 쓰러지면 `awaiting == [.accepter]`, `remainingOpponents.first`가 자동으로 나오지 않는다
  - `bothSidesChooseAfterADoubleKnockout`
  - `batonPassWaitsForTheAccepterToo`
  - `noExperienceMoneyOrPickupInALinkBattle`: 끝난 뒤 임시 게임의 경험치·돈 변화 없음
  - `bagCaptureAndRunAreRefused`
  - `lastPokemonsFaintingTogetherIsADraw`
  - `invalidActionsChangeNothing`
- [ ] **Step 2: 실패 확인** → FAIL
- [ ] **Step 3: 구현** — 분기는 `battle.link != nil`로만 건다. 기존 야생·관장전 경로를 바꾸지 않는다.
- [ ] **Step 4: 통과 확인** — `LinkBattleEngineTests` PASS, 그리고 PetDomain 스킴 전체(`-scheme PetDomain test`) PASS(기존 배틀 회귀 확인)
- [ ] **Step 5: Commit** — `feat(macos): let both nearby trainers choose every switch`

### Task 5: 받은 쪽 시점 (PetDomain)

**Files:**
- Modify: `LocalStatusEffect.swift:5-9`(이름 표기), `isPlayer:`를 쓰는 표기 함수들(`LocalPokemonTransition`, `LocalBattleResidualFeedback`, `LocalMoveEffects`, `LocalBattleWeatherFeedback`, `LocalBattleStatChange`, `LocalBattleConfusion`), `LocalBattleStep.swift`, `LinkBattleEngine.swift`
- Test: `apps/macos/Projects/Domains/Pet/Domain/Tests/LinkBattleViewpointTests.swift`

**Interfaces:**
- Produces:
  - `enum LinkBattleViewpoint { @TaskLocal static var mirrored = false }` — 표기 함수가 `isPlayer`를 쓰기 직전에 `mirrored`면 뒤집는다. 상태·난수에는 쓰지 않는다.
  - `LocalBattleStep.mirrored() -> LocalBattleStep`: player↔opponent, initialPlayerHP↔initialOpponentHP, substitute 쌍, `playerActs`·`faintedSideIsPlayer` 반전, `hitSteps` 재귀.
  - `LinkBattleEngine.viewerGame: TrainerGame` — 화면용 스냅숏. 신청 쪽은 `game` 그대로, 받은 쪽은 자기 파티(원래 순서)를 `pokemon`/`activeID`로, 상대 선두를 `battle.wild`로, `playerStages`↔`opponentStages`·`playerConditions`↔`opponentConditions`를 바꾼 값.
  - 엔진이 받은 쪽에서 해결할 때 `LinkBattleViewpoint.$mirrored.withValue(true) { … }`로 감싸고 돌려주는 단계에 `mirrored()`를 적용한다.

- [ ] **Step 1: 실패하는 테스트 작성**:
  - `theAccepterReadsTheRequestersPokemonAsTheFoe`: 같은 턴, 신청 쪽 문구 "상대 {받은 쪽 개체}의 …", 받은 쪽 문구 "상대 {신청 쪽 개체}의 …"
  - `mirroringDoesNotChangeTheDigest`
  - `mirroredTwiceIsTheOriginalStep`
  - `theAccepterSeesItsOwnPartyInOrder`: `viewerGame.pokemon.map(\.id)`가 받은 쪽 원래 파티 순서
- [ ] **Step 2: 실패 확인** → FAIL
- [ ] **Step 3: 구현** — `isPlayer:` 호출부를 모두 찾아 같은 규칙으로 바꾼다(`grep -rn "isPlayer:" Domains/Pet/Domain/Sources`). "상대의 기술을 흉내 냈다!"처럼 행동 주체 기준 문구는 그대로 둔다.
- [ ] **Step 4: 통과 확인** → PASS
- [ ] **Step 5: Commit** — `feat(macos): show nearby battles from the accepting trainer's side`

### Task 6: 대전 세션 (PetDomain)

**Files:**
- Create: `apps/macos/Projects/Domains/Pet/Domain/Sources/LinkBattleSession.swift`
- Test: `apps/macos/Projects/Domains/Pet/Domain/Tests/LinkBattleSessionTests.swift`

**Interfaces:**
- Consumes: Task 1~5 전부
- Produces:
  - `public enum BattleLinkMessage: Codable, Equatable, Sendable`: `request(TradeTrainer, battleID: UUID, rule: LinkBattleRule, size: LinkBattleSize, appVersion: String, seedHalf: UInt64)`, `accept(TradeTrainer, appVersion: String, seedHalf: UInt64)`, `decline(LinkBattleDecline)`, `ready`, `party([GamePokemon])`, `action(turn: Int, step: Int, BattleLinkAction)`, `digest(turn: Int, String)`, `forfeit`, `recorded(UUID)`, `battleOutcome(UUID, recorded: Bool?)`, `cancel`
  - `public struct LinkBattleSession: Equatable, Sendable` — `TradeSession`과 같은 모양: `phase: Phase`(`requesting`, `incoming`, `choosingEntries`, `exchangingParties`, `battling`, `finished(LinkBattleOutcome?)`, `ended(Ending)`), `Ending`(`declined`, `cancelled`, `peerCancelled`, `disconnected`, `timedOut`, `versionMismatch`, `desynced`, `refusedParty`). 메서드는 `mutating func receive(_:) -> [BattleLinkMessage]`(보낼 메시지), `mutating func enter(_ entries: [GamePokemon]) -> [BattleLinkMessage]`(인원 규칙 위반이면 아무것도 보내지 않음; 맞으면 `ready`, 상대도 `ready`였으면 `party`까지), `mutating func choose(_ action: BattleLinkAction) -> [BattleLinkMessage]`, `mutating func forfeit() -> [BattleLinkMessage]`, `mutating func disconnected()`, `var resultToSave: (UUID, TradeTrainer, LinkBattleOutcome)?`, `mutating func saved(_ ok: Bool) -> [BattleLinkMessage]`(`ok`일 때만 `recorded`).
  - `public enum LinkBattleDecline: String, Codable, Sendable { case refused, notEnoughPokemon, busy }` — `busy`는 받은 쪽에 `linkBattleBlocker`가 있을 때.
  - 받은 `party`가 인원 규칙에 맞지 않으면 `refusedParty`로 끝낸다.
  - 해시는 **턴 도중 선택까지 끝난 뒤** 한 번 보낸다. 결과는 마지막 해시가 맞은 순간에만 `resultToSave`가 된다. 기권은 해시 없이 즉시 결과(기권한 쪽 패, 상대 승).

- [ ] **Step 1: 실패하는 테스트 작성** — 메모리 안 두 세션을 서로 메시지로 잇는 도우미로:
  - `aFullBattleRecordsOppositeOutcomes`
  - `partiesAreSentOnlyAfterBothAreReady`: 한쪽만 `enter` → 보낸 메시지에 `party` 없음
  - `aFreeBattleAllowsDifferentCounts`: 2 대 5로 끝까지 진행
  - `anAccepterWithTooFewPokemonDeclinesWithTheReason`
  - `aPartyBreakingTheSizeRuleIsRefused`
  - `leavingWhileChoosingEntriesRecordsNothing`
  - `aDifferentAppVersionEndsBeforeTheBattle`
  - `anIllegalPartyEndsWithRefusedParty`
  - `aDigestMismatchVoidsTheBattle`
  - `disconnectingMidBattleSavesNothing` (행동 고르기, 상대 기다리기, 턴 도중 선택 기다리기 세 시점)
  - `disconnectingBeforeTheLastDigestSavesNothing`
  - `forfeitIsALossForTheForfeiterAndAWinForThePeer`
  - `forfeitCrossingTheLastActionStillCountsAsForfeit` (Review Focus 2)
  - `aFailedSaveSendsNoRecorded` (Review Focus 5)
  - `outcomeQueryAnswersFromRecentIDs`: `battleOutcome(id, recorded: nil)` 질의 → 기록 있으면 `true`, 16개 밖이면 `true`, 없으면 `false`
- [ ] **Step 2: 실패 확인** → FAIL
- [ ] **Step 3: 구현** — 시간 초과(신청 60초)는 교환처럼 바깥(Presentation)이 재고 세션에 `timedOut`을 알린다.
- [ ] **Step 4: 통과 확인** → PASS
- [ ] **Step 5: Commit** — `feat(macos): settle nearby battles turn by turn and void broken ones`

### Task 7: 연결 (LocalTrade)

**Files:**
- Modify: `apps/macos/Projects/Platform/LocalTrade/Sources/BonjourTradeLink.swift`, `apps/macos/Projects/App/Project.swift`(`NSBonjourServices`에 `_pokeailday-battle._tcp`), `TradeExchange.swift:187-200`(프로토콜 이름은 유지)
- Create: `apps/macos/Projects/Domains/Pet/Domain/Sources/BattleLink.swift`
- Test: `apps/macos/Projects/Platform/LocalTrade/Tests/BonjourTradeLinkTests.swift`

**Interfaces:**
- Produces:
  - `public final class BonjourLink<Message: Codable & Sendable>` — `init(serviceType: String, appVersion: String? = nil, advertises: Bool = true)`. TXT에 `appVersion`이 있으면 `v`로 싣는다. `public private(set) var peerVersions: [UUID: String]`를 `onPeers` 직전에 채운다.
  - `public typealias BonjourTradeLink = BonjourLink<TradeMessage>`, `BonjourTradeLink()`는 지금과 같은 서비스·동작(기존 호출부 수정 없음). `extension BonjourLink: TradeLink where Message == TradeMessage {}`
  - `public protocol BattleLink: AnyObject`(PetDomain) — `TradeLink`와 같은 멤버를 `BattleLinkMessage`로, 그리고 `var peerVersions: [UUID: String] { get }`. `extension BonjourLink: BattleLink where Message == BattleLinkMessage {}`
  - `BonjourLink.battleServiceType = "_pokeailday-battle._tcp"`

- [ ] **Step 1: 실패하는 테스트 작성** — `battleMessagesRoundTripOverTCP`(같은 Mac 두 링크, `advertises: false`, 포트 직접 연결, `.action`·`.digest` 왕복), 기존 교환 테스트는 그대로 통과해야 한다.
- [ ] **Step 2: 실패 확인** — `xcodebuild ... -scheme LocalTrade -destination 'platform=macOS' test` → FAIL
- [ ] **Step 3: 구현** — 최대 메시지 길이는 파티 6마리를 담도록 교환 값(256 KiB)을 그대로 쓴다.
- [ ] **Step 4: 통과 확인** — LocalTrade 스킴 전체 PASS
- [ ] **Step 5: Commit** — `feat(macos): advertise nearby battles on their own Bonjour service`

### Task 8: 원작 그림과 카드 뒷면 (Resources, Presentation)

**Files:**
- Modify: `scripts/export-hgss-gym-leader-artwork.py`(주인공 남·여 정면 그림 추가) 또는 같은 방식의 새 스크립트, `apps/macos/Projects/App/Resources/ASSET_SOURCES.md`, 트레이너 카드 뒷면 뷰(`HGSSTrainerCardScreen.swift`)
- Test: 트레이너 카드 렌더 테스트(기존 카드 테스트 파일)

**Interfaces:**
- Produces: `HGSSGymLeaderArtwork/`(또는 새 폴더)의 주인공 정면 그림 리소스 이름 `link-trainer-male`, `link-trainer-female`; `HGSSTrainerCardScreen`은 `TrainerGame.linkBattleTotals`를 읽어 뒷면에 W·L을 그린다.

- [ ] **Step 1: 원작 위치 확인** — 고정 커밋 `a/0/5/8`에서 주인공 트레이너 종류의 정면 그림 멤버 번호, `overlay_trainer_card_main`의 LINK BATTLES·W·L 출력 좌표, 콜로세움 배틀 배경 번호, 통신대전에서 가방을 눌렀을 때 문구(`battle_controller_player.c`)를 찾아 이 계획 아래 "확인 기록"에 적는다.
- [ ] **Step 2: 실패하는 테스트 작성** — `theBackShowsLinkBattleWinsAndLosses`: 12승 3패 카드 뒷면 렌더에서 W·L 칸 영역이 0승 0패 렌더와 다르다. 매니페스트 해시 검사(스크립트의 오프라인 검증)
- [ ] **Step 3: 구현** — 추출은 정수 배율·최근접 보간. 배경이 이미 추출본에 없으면 일반 배경을 쓰고 `hgss-interface.md` 차이 목록에 적는다.
- [ ] **Step 4: 통과 확인** — 테스트 PASS, 추출 스크립트 오프라인 검증 PASS
- [ ] **Step 5: Commit** — `feat(macos): add link battle trainer art and the card's link battle row`

### Task 9: 통신 메뉴 (Presentation)

**Files:**
- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/PetView.swift:5-37,428`(`.trade` 제목 "통신", 화면 연결), `PetView+Status.swift:40,136`
- Create: `apps/macos/Projects/Domains/Pet/Presentation/Sources/HGSSCommunicationMenu.swift`
- Test: `apps/macos/Projects/Domains/Pet/Presentation/Tests/HGSSCommunicationMenuTests.swift`, `HGSSVisualAuditTests.swift`

**Interfaces:**
- Produces: `HGSSCommunicationMenu(onTrade: () -> Void, onBattle: () -> Void, onBack: () -> Void)`; `PopoverDestination.trade`는 그대로 두고(단축키·순서 유지) 제목만 바꾼다. 진행 중 교환·대전이 있거나 알림에서 들어오면 이 화면을 건너뛴다.

- [ ] **Step 1: 실패하는 테스트 작성** — `downThenEnterOpensBattle`(키 125 → 36), `escReturnsToTheMenu`(53), `anActiveTradeSkipsTheChooser`. 감사 렌더 `communication-menu`(한·영).
- [ ] **Step 2: 실패 확인** → FAIL
- [ ] **Step 3: 구현** — `HGSSMenuHeading` + `HGSSMenuButtonLabel` 두 줄 + `HGSSPromptBar`. 문구: 제목 "통신", 항목 "교환"·"대전", 안내 "근처 트레이너와 교환하거나 대전해요."
- [ ] **Step 4: 통과 확인** — 테스트 PASS, `make ui-check`의 새 PNG 확인
- [ ] **Step 5: Commit** — `feat(macos): rename Trade to Communication and choose trade or battle`

### Task 10: 대전 목록·신청 화면과 진행 (Presentation, App)

**Files:**
- Create: `apps/macos/Projects/Domains/Pet/Presentation/Sources/LinkBattleCenter.swift`(`TradeCenter`와 같은 역할), `HGSSLinkBattleScreen.swift`(목록·규칙 창·대기·받기), `apps/macos/Projects/App/Sources/TokenUsageStore+LinkBattle.swift`
- Modify: `apps/macos/Projects/Domains/Pet/Domain/Resources/localization-en.json`
- Test: `apps/macos/Projects/Domains/Pet/Presentation/Tests/LinkBattleCenterTests.swift`, `HGSSVisualAuditTests.swift`

**Interfaces:**
- Consumes: `BattleLink`, `LinkBattleSession`, `TrainerGame.record/confirm/retractLinkBattle`
- Produces:
  - `public final class LinkBattleCenter` — `init(link: BattleLink, appVersion: String, timing: TradeCenter.Timing = .init(), game: @escaping () -> TrainerGame, apply: @escaping (_ command: String, _ change: (inout TrainerGame) -> Void) -> Bool)`(`TradeCenter`와 같은 시그니처); `var peers: [TradeTrainer]`, `var session: LinkBattleSession?`, `var engine: LinkBattleEngine?`, `var pendingSteps: [LocalBattleStep]`, `var notice: String?`, `var onAttention: ((TradeTrainer, String) -> Void)?`; `func open()`, `func close()`, `func request(_ peer: TradeTrainer, rule: LinkBattleRule, size: LinkBattleSize)`, `func answer(_ accept: Bool)`, `func choose(_ action: BattleLinkAction)`, `func forfeit()`.
  - 확인 전 기록이 있는 상대가 목록에 보이면 신청 없이 연결해 `battleOutcome`을 묻고, `recorded == false`면 `retractLinkBattle` 후 "지난 대전이 상대에게 기록되지 않아 전적에서 뺐어요."를 한 번 보여 준다.
  - 패널을 닫아도 `close()`는 부르지 않는다(교환과 같다). 10분 무세션이면 알리기를 멈춘다.
- [ ] **Step 1: 실패하는 테스트 작성** — 메모리 링크 두 개로:
  - `requestAcceptAndFinishRecordsBothSides`
  - `aDeclineShowsTheOriginalRefusal`
  - `noAnswerInSixtySecondsWithdrawsTheRequest`(Timing 축소)
  - `aDifferentVersionIsDimmedAndCannotBeRequested`
  - `anUnconfirmedBattleIsRetractedWhenThePeerDidNotRecordIt`
  - `resultIsSavedWhileThePanelIsClosed` (Review Focus 4)
  - `aShortPartyDimsThreeAndSix`: 파티 2마리 → 인원 창에서 3vs3·6vs6을 고르면 원작 "Three/Six Pokémon are needed." 렌더, 신청 없음
  - 감사 렌더: 목록(빈 목록, 전적 있는 줄, "첫 대전", 버전 다름, 7자 이름 + "999승 999패 999무"), 레벨 규칙 창, 인원 규칙 창, 설명, 응답 기다림, 받기 예/아니요("플랫배틀(3vs3)") — 한·영
- [ ] **Step 2: 실패 확인** → FAIL
- [ ] **Step 3: 구현** — 목록 줄은 교환 화면의 트레이너 카드 줄을 쓰고 오른쪽에 전적을 `hgssFit`으로 붙인다. 규칙 창은 앱이 이미 가진 원작 고르기 창을 쓴다. 문구는 스펙 "원작 근거" 표, 한국어는 Bulbapedia 대조 결과를 이 계획 "확인 기록"에 적는다. `TokenUsageStore+LinkBattle`은 `makeTradeCenter`와 같은 모양으로 `BonjourLink<BattleLinkMessage>(serviceType: BonjourLink.battleServiceType, appVersion: "\(version) (\(build))")`를 만든다.
- [ ] **Step 4: 통과 확인** — 테스트 PASS, `make ui-check`, 새 화면 PNG를 `ui-qa` 에이전트로 점검
- [ ] **Step 5: Commit** — `feat(macos): find, challenge and answer nearby trainers for battle`

### Task 11: 참가 포켓몬 고르기 화면 (Presentation)

**Files:**
- Create: `apps/macos/Projects/Domains/Pet/Presentation/Sources/HGSSLinkBattleEntryScreen.swift`
- Modify: `HGSSPartyContextMenu.swift`(ENTER / NO ENTRY 항목), `HGSSPartyGrid.swift`(카드의 순서·NOT ENTERED 표시), `localization-en.json`
- Test: `apps/macos/Projects/Domains/Pet/Presentation/Tests/HGSSLinkBattleEntryScreenTests.swift`, `HGSSVisualAuditTests.swift`

**Interfaces:**
- Consumes: `LinkBattleSize`, `LinkBattleParty.prepared`(카드에 회복된 값 표시), `LinkBattleCenter.enter(_:)`
- Produces: `HGSSLinkBattleEntryScreen(party: [GamePokemon], size: LinkBattleSize, waiting: Bool, onConfirm: ([GamePokemon]) -> Void, onCancel: () -> Void)`; `LinkBattleCenter.enter(_ entries: [GamePokemon])`(Task 10의 클래스에 더한다).

- [ ] **Step 1: 원작 위치 확인** — `party_menu.c`의 ENTER 문맥(1700~1747행)에서 순서 글자와 NOT ENTERED를 그리는 위치·글자색, CONFIRM 버튼 위치를 찾아 "확인 기록"에 적는다.
- [ ] **Step 2: 실패하는 테스트 작성**:
  - `enterAddsInOrderAndNoEntryRemoves`: 카드 1→Enter→ENTER, 카드 3→ENTER → 엔트리 [1, 3], 카드 1 NO ENTRY → [3]
  - `confirmIsDisabledUntilTheSizeIsMet`: three에서 2마리일 때 CONFIRM 눌러도 `onConfirm` 호출 없음
  - `aFourthEntryInThreeShowsTheOriginalLimit`: "No more than three Pokémon may enter." 렌더
  - `sixWithExactlySixStartsFull`: 순서만 바꿀 수 있음
  - `waitingShowsAwaitingYourFriend`: `waiting: true`일 때 하단 문구 렌더
  - 감사 렌더: three·six·free, 0/일부/전부 참가, 기다림 — 한·영
- [ ] **Step 3: 실패 확인** — `-scheme PetPresentation -only-testing:PetPresentationTests/HGSSLinkBattleEntryScreenTests` → FAIL
- [ ] **Step 4: 구현** — 기존 파티 화면 부품만 쓴다. 키보드: 방향키 이동, Enter 선택 창, Esc 닫기/그만두기.
- [ ] **Step 5: 통과 확인** — PASS, `make ui-check`, `ui-qa` 점검
- [ ] **Step 6: Commit** — `feat(macos): choose nearby battle entries on the original party screen`

### Task 12: 배틀 화면 연결 (Presentation)

**Files:**
- Modify: `apps/macos/Projects/Domains/Pet/Presentation/Sources/PetView+BattleContent.swift:16-238`(`store.game`·`store.localBattleSteps` 참조를 `battleGame`·`battleSteps`로), `HGSSBattleCommandScreen.swift`(가방 막기, 도망 → 기권), `TokenUsageViewState.swift:19,101`
- Test: `apps/macos/Projects/Domains/Pet/Presentation/Tests/LinkBattleScreenTests.swift`

**Interfaces:**
- Consumes: `LinkBattleCenter.engine?.viewerGame`, `pendingSteps`, `choose`, `forfeit`
- Produces: `PetView.battleGame: TrainerGame { linkBattle?.engine?.viewerGame ?? store.game }`, `battleSteps: [LocalBattleStep]`. 통신대전 중 명령은 `store` 대신 `LinkBattleCenter.choose`로 간다.

- [ ] **Step 1: 실패하는 테스트 작성**:
  - `waitingShowsTheCommunicatingLine`: 내가 고른 뒤 메시지 상자 영역이 "통신 중입니다. 잠시 기다려 주십시오..." 기대 렌더와 같다
  - `bagShowsItemsCannotBeUsed`, `runAsksToForfeit`(예 → `forfeit()` 호출)
  - `theAccepterSeesItsOwnPokemonAtTheBottom`
  - `disconnectStopsPlaybackAndShowsTheNotice`
  - `resultLinesMatchTheOriginal`: 승·패·무 세 문구 렌더
  - 기존 야생·관장전 화면 테스트가 그대로 통과(참조 교체 회귀)
- [ ] **Step 2: 실패 확인** → FAIL
- [ ] **Step 3: 구현** — 통신대전이 아닐 때 `battleGame == store.game`이 되게 해 기존 경로를 바꾸지 않는다.
- [ ] **Step 4: 통과 확인** — PetPresentation 스킴 전체 PASS, `make ui-check`
- [ ] **Step 5: Commit** — `feat(macos): play nearby battles on the original battle screen`

### Task 13: 계약 문서와 마무리

**Files:**
- Modify: `docs/adr/0002-local-game-and-online-services.md`, `docs/specs/2026-11-09-client-server-responsibilities.md`, `docs/domain/local-single-player.md`(근처 대전 절), `docs/guides/macos-controls.md`(통신 메뉴·대전 키), `docs/design/hgss-interface.md`(차이 목록), `docs/specs/2026-11-28-local-network-battle.md`(Status, 완료 기록), `docs/specs/README.md`

- [ ] **Step 1: 문서 갱신** — ADR·책임 명세에 "근처 대전은 서버 없는 예외(2026-11-28 승인)" 한 줄씩, 로컬 모험에 규칙·전적·끊김 요약과 스펙 링크.
- [ ] **Step 2: 전체 확인** — `make check`, `make macos-test`, `make ui-check`, `make macos-audit-en`, `make layout-check`(문서 링크), `git diff --check` → 모두 통과
- [ ] **Step 3: 실제 앱 확인** — `pokeailday-app-qa` 스킬로 격리 홈 두 개: 싱글·플랫 각 1회, 3vs3·6vs6·자유(수가 다른 자유) 각 1회, 기권, 대전 도중 한쪽 앱 종료, 패널을 닫은 채 끝나기. 서로 다른 두 Mac(Wi‑Fi 끄기·덮개 닫기)은 사용자 확인으로 남긴다. 결과를 스펙 완료 기록에 적는다.
- [ ] **Step 4: Commit** — `docs: record nearby battles as a serverless exception`

## 확인 기록

(Task 8·10에서 찾은 원작 멤버 번호, 좌표, 배경, 가방 문구, 한국어 대조 근거를 여기에 적는다.)

**Task 8 (2026-11-28, pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`)**

- 주인공 정면 그림: `files/a/0/5/8`(SHA-256 `f3d726e4…640fdb`)에서 트레이너 종류 0(`TRAINERCLASS_PKMN_TRAINER_ETHAN`) 멤버 0~4, 종류 1(`…_LYRA`) 멤버 5~9(종류 × 5: NCGR, NCLR, NCER, NANR, NCBR). 각각 80×80 셀 하나, 시퀀스 하나. 매니페스트 `leaders`의 `link-trainer-male`·`link-trainer-female`, 그림 `link-trainer-male-0`·`link-trainer-female-0`. 원작 통신대전은 상대의 유니온룸 모습 종류(`battle_setup.c` 378~382행 `GetUnionRoomAvatarAttrBySprite`)를 쓰지만, 이 앱의 모습은 남·여 둘뿐이라 스펙대로 주인공 그림을 쓴다. 관장 그림과 달리 등장 시퀀스 1이 없다(시퀀스 0만).
- 카드 뒷면 LINK BATTLES: `asm/overlay_trainer_card_main.s` 창 9(0부터 센 창 표 9번 `07 02 08 1C 02`: 타일 x2·y8, 28×2 타일 → DS x16·y64, 폭 224). `ov51_021E7208`이 라벨 `msg_0727` 9를 창 x0, "W"(23)를 x112, 승(`+0x3C`)을 오른쪽 끝 x160, "L"(24)을 x176, 패(`+0x40`)를 오른쪽 끝 x224에 4자리로 찍는다. 승·패는 `sub_020693AC`에서 9999로 자르고 지역+Wi-Fi 합(`GAME_STAT` 22+27, 23+28). 무승부 칸은 없다. 앱 좌표: 기존 뒷면 줄처럼 y = 64+1 = 65, 라벨은 뒷면 라벨 열 x22, 나머지는 뒷면 값 열과 같은 +2 이동 → "승/W" x130, 승 오른쪽 x178, "패/L" x194, 패 오른쪽 x242.
- 콜로세움 배경: `battle_setup.c` `sub_020520B0`(통신대전 준비, 325행) `BATTLE_BG_BUILDING_1`(6), `TERRAIN_BUILDING`. 이미 추출한 `HGSSBattlefieldArtwork/battlefield-building-0`(char 9, palette 194, 그린 전투에서 사용)과 같은 배경이므로 새로 추출하지 않는다. 일반 배경 대체 없음.
- 가방 문구: `battle_controller_player.c` 408~409행, 배틀 종류에 `BATTLE_TYPE_LINK | BATTLE_TYPE_FRONTIER`가 있으면 `msg_0197` 593 "Items can't be used here."를 띄운다(확인).

**Task 10 (2026-11-28, pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`)**

- 원작 영어 문구는 고정 커밋의 `files/msgdata/msg/msg_NNNN.json`을 받아 확인했다: `msg_0046` 1 "Which Battle Mode would you like to play?", 6(싱글·플랫 부분) "Single Battle is for two Trainers with one or more Pokémon each. / Each Trainer can have one Pokémon in battle at a time. / Flat Battle is for Pokémon over Lv. 50. / All Pokémon will become Lv. 50 for the battle."; `msg_0182` 1 "Waiting for {name}’s response...", 5 "{name} refused...", 25·28 "{name} has contacted you. Start a Single/Flat Battle?"; `msg_0300` 108·111 "Three/Six Pokémon are needed."; `msg_0018` 24 "Awaiting your friend’s selection. Please wait a moment."; 목록 창 항목은 `msg_0191` 6 SINGLE BATTLE, 10 FLAT BATTLE, 11 INFO, 12 EXIT(앱 영어는 다른 메뉴처럼 첫 글자만 대문자: Single Battle·Flat Battle·Info·Quit).
- 한국어 대조: Bulbapedia(`bulbapedia.bulbagarden.net`)가 자동 요청을 403으로 거절해 **대조하지 못했다**. 한국어는 스펙 "흐름"·"화면 설계"의 문구(싱글배틀·플랫배틀·설명 듣기·그만두기, "어떤 배틀 모드로 하겠습니까?", "{이름}의 응답을 기다리고 있습니다...", "{이름}에게서 연락이 왔습니다. …을 시작하겠습니까?")를 그대로 썼고, 스펙에 없는 원작 문장(거절 "{이름}에게 거절당했습니다...", 포켓몬 수 "포켓몬이 3마리/6마리 필요합니다.", 설명 네 문장, 결과 "…에게 이겼다!/졌다!/…와 비겼다!")은 앱의 원작 대사 말투(합니다체·반말 결과)로 옮겼다. 한국어판 ROM 문구와는 대조하지 않았다.
- 인원 규칙(3vs3·6vs6·자유)과 그 설명 세 문장, "몇 마리로 배틀하겠습니까?"는 원작에 없는 앱 문구다.

**Task 11 (2026-11-28, pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`)**

- 선택 창: `party_menu.c` 1693~1711행 `sub_0207B23C`. `sub_0207B364`가 0(참가 불가)이면 SUMMARY·QUIT, 1(아직 안 들어감)이면 **ENTER**·SUMMARY·QUIT, 2(들어감)이면 **NO ENTRY**·SUMMARY·QUIT. 앱도 ENTER/NO ENTRY, SUMMARY, QUIT을 둔다(`HGSSPartyContextMenu.entryOptions`). 닫기 항목은 원작에서 QUIT(`msg_0300` 135)이고 하단 버튼은 CANCEL(1)이라 둘은 원작에서도 다른 말이다. 문구 `msg_0300` 137 ENTER, 138 NO ENTRY(`party_context_menu.c` 456~457행).
- 카드: 이 문맥(`PARTY_MENU_CONTEXT_UNION_ROOM_BATTLE_SELECT` 등)은 `PartyMenu_DrawPanels_FrontierFacilityEntry`(`party_menu.c` 1237행)로 카드를 그린다. `sub_0207A174(..., FALSE)`가 HP 막대 칸을 지우고(1129~1131행) 이름·레벨만 쓴 뒤, `sub_0207D8EC`→`sub_0207DD7C`(`party_context_menu.c` 695~725·876~890행)가 **기술머신의 ABLE!과 같은 창 `MON1_COMPAT`(카드 안 타일 x6·y4 → DS x48·y32)**에 순서 `msg_0300` 152+i(FIRST~SIXTH) 또는 150 NOT ENTERED(151 BANNED는 이 앱에 없음)를 `FONT_SYSTEM`, 글자색 `MAKE_TEXT_COLOR(15, 14, 0)`(흰 글자·회색 그림자, ABLE!과 같다)로 찍는다. 앱은 기존 `HGSSPartyCard(compatibility:)`(HP 막대 없는 카드, x92·y64)를 그대로 쓴다.
- CONFIRM / CANCEL: `party_context_menu.c` 93~95·415~422행. CONFIRM 창 30 = 타일 x25·y20, 7×2(DS x200·y160), CANCEL 창 31 = 이 문맥에서 top 22로 내려 타일 x26·y22, 5×2(DS x208·y176). 글자는 창 가운데, 색 `MAKE_TEXT_COLOR(15, 14, 0)`(`sub_0207D998`). 앱은 파티 화면과 같은 하단 줄(안내 + `HGSSButtonStyle` 버튼)에 "결정"·"취소"를 오른쪽에 둔다.
- 동작: ENTER는 첫 빈 자리에 넣고, 마지막 자리를 채우면 커서를 CONFIRM으로 옮긴다(`party_menu_list_items.c` 561~575행, `sub_0207AB84(partyMenu, 6)`). 자리가 다 찼으면 `msg_0300` 112~115(3마리면 113 "No more than three Pokémon may enter.")를 창 34에 띄운다. NO ENTRY는 그 자리를 빼고 뒤를 당긴다(605~628행). CONFIRM에서 수가 모자라면 `PartyMenu_SelectedBattleTeamComplianceCheck`(`party_menu.c` 1957행)가 108(3)·111(6)·30("Choose a Pokémon.", 그 밖)을 띄운다. 자유 규칙은 원작에 없어 30을 쓴다.
- 한국어(번째·참가하기·참가 취소·참가 안 함·"포켓몬은 3마리까지만 참가할 수 있습니다.")는 한국어판 ROM·Bulbapedia와 대조하지 못했다(Task 10과 같은 이유). 앱 메뉴 말투로 옮겼다.

**Task 12 (2026-11-28, pret/pokeheartgold `e1d5a4606640e31c44d36714ad0b5cdd9c8763fd`)**

- 배틀 화면 문구는 `msg_0197`에서 가져왔다. 923 "Communicating.\nPlease stand by..."(내가 고른 뒤), 593 "Items can’t be used here."(가방), 955 "Would you like to forfeit the match\nand quit now?"(도망·화면 나가기), 956 "{name}\nforfeited the match!"(상대 기권, 결과 앞), 970 "You are challenged by\n{name}!"(시작), 974 "{name} sent out\n{pokemon}!", 990 "{name} withdrew\n{pokemon}!"(상대 교대 때 불러들임), 785·787·789 결과. 한국어("통신 중입니다.", "여기서는 도구를 사용할 수 없습니다.", "기권하시겠습니까?", "…이/가 승부를 포기했다!", "…이/가 승부를 걸어왔다!", "…은/는 …을/를 불러들였다!")는 한국어판 ROM과 대조하지 못했다(Task 10과 같은 이유).
- 상대 그림은 Task 8의 `link-trainer-male`/`-female`이고 시퀀스 1이 없어 등장 컷인 없이(`intro: nil`) 트레이너 등장만 재생한다. 배경은 Task 8의 `battlefield-building-0`.
- 원작은 반동·연속 기술처럼 기술이 포켓몬을 붙잡는 턴에 명령 창을 건너뛰어 교대할 수 없다. 엔진은 그 턴의 교대를 받아 주므로 통신대전 화면이 포켓몬 버튼을 흐리게 하고 교대를 보내지 않는다(`LinkBattlePresentation.canSwitch`). 야생·체육관 화면은 이 경우에도 교대를 막지 않는다(기존 동작, 바꾸지 않음).
