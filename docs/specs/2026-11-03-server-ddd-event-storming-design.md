# Feature Spec: 서버 DDD와 도메인 이벤트 스토밍

> Status: Approved
> Owner: PokeAIlday
> Last verified against code: Not applicable - architecture design
> Related plan: To be created after approval

## Intent

PokeAIlday는 로컬 AI 코딩 사용량을 성장 경험으로 바꾸는 앱에서 시작하지만,
계정 동기화, 관장/NPC전, PvP, 수집, 퀘스트, 소셜 기능까지 확장할 수 있다.
서버는 이 기능을 하나의 Spring Modulith 배포물 안에서 분리된 도메인으로
구성한다. 각 도메인은 자신의 상태와 규칙을 소유하고, 다른 도메인의 테이블이나
내부 클래스를 직접 읽지 않는다.

이 문서는 현재 Swift 앱의 `TrainerGame`과 서버의 빈 모듈 골격을 바탕으로
이벤트 스토밍 결과, bounded context, aggregate, 명령·이벤트 계약, 데이터
소유권, 확장 규칙을 정한다.

## Scope

### In scope

- 계정, 기기, 사용량, 진행, 수집, 조우, 전투, 경쟁, 실시간 전달, 게임 데이터의 도메인 경계
- 현재 로컬 앱 행동과 후속 서버 기능을 잇는 명령·이벤트 흐름
- Spring Modulith 패키지/공개 API/도메인 이벤트 규칙
- 멱등성, 낙관적 버전, outbox, 개인정보, 오프라인 복구 규칙
- future domain을 추가할 때 지켜야 할 확장 규칙

### Out of scope

- OAuth, 동기화, 전투, PvP의 실제 API·DB·UI 구현
- HGSS 데이터 전체와 배틀 공식의 완성
- 랭킹, 길드, 결제, 푸시 알림의 제품 정책 확정
- 별도 마이크로서비스, Redis, realtime gateway 도입

## Evidence and decisions

| Statement                                                                                                | Kind                    | Evidence or approver                                                                  |
| -------------------------------------------------------------------------------------------------------- | ----------------------- | ------------------------------------------------------------------------------------- |
| macOS 앱은 로컬 JSONL을 읽어 Claude/Codex 총 토큰을 계산한다.                                            | Current fact            | `apps/macos/Projects/Platform/TokenUsageTracking/Sources/LocalTokenUsageReader.swift` |
| 앱은 한 개의 `TrainerGame` 안에서 스타터, 파티, 소지품, 조우, 야생 전투, 진행을 함께 변경한다.           | Current fact            | `apps/macos/Projects/Domains/Pet/Domain/Sources/TrainerGame.swift`                    |
| 서버에는 identity, usage, progression, roster, battle, matchmaking, realtime, platform, catalog, gamesync 모듈이 있다. | Current fact            | `services/api/src/main/kotlin/com/pokeailday`의 모듈별 `@PackageInfo` 마커                       |
| 서버 플랫폼은 Kotlin/JVM 25, Spring Boot MVC, Spring Modulith, PostgreSQL, jOOQ, Flyway를 사용한다.      | Approved decision       | `docs/adr/0001-server-platform.md`                                                    |
| 원시 프롬프트, 응답, 코드, 원시 로그는 서버로 보내지 않는다.                                             | Approved product policy | `docs/product/overview.md`                                                            |
| 모든 쓰기 명령은 멱등 키와 상태 버전으로 재시도와 경합을 처리한다.                                       | Approved decision       | `docs/specs/2026-11-02-monorepo-kotlin-server-design.md`                              |
| 클라이언트가 보낸 사용량은 원시 로그 없이 서버가 독립적으로 진위를 증명할 수 없다.                       | Design constraint       | Privacy policy와 현재 로컬 파서에서 도출                                              |

## Architecture approach

세 가지 접근을 검토했다.

1. `TrainerGame` 하나를 서버 aggregate로 옮긴다. 초기 동기화는 빠르지만,
   전투·파티·소지품·진행·경쟁 기능이 한 버전 잠금과 한 테이블에 묶인다.
2. 각 기능을 독립 마이크로서비스로 나눈다. 독립 배포는 가능하지만 현재
   Railway 비용 목표와 운영 규모에 비해 분산 트랜잭션·관측·배포 복잡도가 크다.
3. **선택: 이벤트를 경계로 분리한 모듈러 모놀리스**. 한 PostgreSQL과 한
   Spring Boot 배포물을 유지하되, 각 context가 aggregate와 테이블을 소유한다.
   교차 도메인 변화는 영속된 도메인 이벤트와 process manager가 연결한다.

선택안은 현재의 낮은 운영비를 유지하면서, 미래 context를 모듈로 추가하거나
부하가 검증된 부분만 나중에 분리할 수 있다.

## Ubiquitous language

| 용어                | 의미                                                          |
| ------------------- | ------------------------------------------------------------- |
| Account             | GitHub OAuth로 식별되는 제품 사용자                           |
| Device              | 한 Account에 등록된 macOS 설치본. 사용량 보고와 동기화의 주체 |
| Usage claim         | 기기가 원시 로그 없이 제출하는 정규화 전 사용량 변화 주장     |
| Usage policy        | 모델 식별자와 당시 규칙 버전으로 사용량을 분류하는 정책       |
| XP ledger           | 확정 XP 증감의 불변 기록                                      |
| Progression profile | 레벨, XP, 진화 대기 등 진행 상태                              |
| Companion           | 사용자가 보유한 개별 게임 캐릭터 인스턴스                     |
| Party               | 전투에 참여할 Companion 배치                                  |
| Gym Badge           | 관장전 승리로만 획득하는 계정 단위 상점 해금 증표             |
| Inventory stack     | 볼·회복품·PP 아이템처럼 수량으로 보유하는 소모품 잔량         |
| Encounter           | 활동에서 생성된 NPC/야생/관장 도전 기회                       |
| Battle              | 규칙 버전과 결정론적 난수로 재생 가능한 한 번의 전투          |
| Reward              | 전투나 퀘스트 결과로 확정되는 재화·아이템·경험치              |
| Ruleset             | 모델 정규화·진행·전투·보상에 적용되는 버전 고정 규칙 집합     |

`usage claim`은 중요하다. 서버는 기기가 제출한 사용량을 스키마, 기기 소유권,
단조 카운터, 중복, 속도 제한으로 검사할 수 있지만 원시 로그를 받지 않는 한
실제 토큰 사용을 암호학적으로 증명할 수는 없다. 서버 권위는 **수락한 claim
스트림의 중복 제거와 규칙 적용**을 뜻한다.

## Event storming

아래 표에서 명령은 사용자가 요청하거나 시스템이 실행하는 의도이고, 이벤트는
이미 일어난 사실이며, 정책은 이벤트를 보고 다음 행동을 결정한다.

| Actor / external system | Command                     | Aggregate                      | Domain event                                                                   | Policy / next command                       | Read model               |
| ----------------------- | --------------------------- | ------------------------------ | ------------------------------------------------------------------------------ | ------------------------------------------- | ------------------------ |
| Developer / GitHub      | `SignInWithGitHub`          | Account                        | `AccountRegistered`, `AccountLinkedToGitHub`                                   | 첫 로그인 후 기기 등록 허용                 | Account summary          |
| macOS app               | `RegisterDevice`            | Device                         | `DeviceRegistered`, `DeviceRevoked`                                            | 활성 기기에만 동기화 토큰 발급              | Device list              |
| macOS app               | `SubmitUsageBatch`          | UsageBatch                     | `UsageBatchAccepted`, `UsageBatchRejected`, `UsageBatchReplayed`               | 수락된 claim을 분류                         | Sync receipt             |
| Usage policy            | `ClassifyUsageClaim`        | UsageClaim                     | `UsageClaimClassified`, `UsageClaimHeldForClassification`                      | 분류된 claim만 XP 계산                      | Unclassified usage inbox |
| Progression policy      | `CreditProgression`         | ProgressionProfile, XP ledger  | `XpCredited`, `ProgressionAdvanced`, `EvolutionBecameAvailable`                | 임계값 도달 시 조우 적격성 평가             | Progress summary         |
| Player                  | `ChooseEvolution`           | Companion                      | `CompanionEvolved`, `EvolutionDeferred`                                        | 보류는 현재 배치에서 반복 제안하지 않음     | Companion detail         |
| Encounter policy        | `CreateEncounter`           | Encounter                      | `EncounterCreated`, `EncounterExpired`, `EncounterDismissed`                   | NPC/관장전 시작 요청 허용                   | Available encounters     |
| Player / system         | `StartBattle`               | Battle                         | `BattleCreated`, `BattleSeedCommitted`, `TurnStarted`                          | battle이 유효하면 행동 수락                 | Battle view              |
| Player                  | `SubmitBattleAction`        | Battle                         | `BattleActionAccepted`, `TurnResolved`, `BattleFinished`, `BattleSeedRevealed` | 종료 시 보상 처리                           | Battle timeline          |
| Reward policy           | `GrantRewards`              | RewardGrant, Wallet, Inventory | `RewardsGranted`, `ItemGranted`, `CurrencyGranted`                             | 컬렉션/퀘스트 갱신                          | Reward receipt           |
| Player                  | `EnterMatchmaking`          | MatchTicket                    | `MatchmakingEntered`, `MatchFound`, `MatchmakingCancelled`                     | 매치 후 public Battle API로 PvP battle 생성 | Queue status             |
| Realtime connector      | `DeliverBattleNotification` | Delivery cursor                | `BattleEventDeliveryRecorded`                                                  | 전달 실패는 HTTP event cursor 복구          | Connection status        |

### Primary flow: usage to progression

```mermaid
flowchart LR
    A[macOS local log] --> B[SubmitUsageBatch]
    B --> C[UsageBatch]
    C --> D[UsageBatchAccepted]
    D --> E[Usage policy]
    E --> F[UsageClaimClassified]
    F --> G[Progression]
    G --> H[XpCredited]
    H --> I[ProgressionAdvanced]
    I --> J[Encounter policy]
    J --> K[EncounterCreated]
```

### Primary flow: battle to reward

```mermaid
flowchart LR
    A[StartBattle] --> B[BattleCreated]
    B --> C[BattleSeedCommitted]
    C --> D[SubmitBattleAction]
    D --> E[TurnResolved]
    E --> F[BattleFinished]
    F --> G[BattleSeedRevealed]
    F --> H[Reward policy]
    H --> I[RewardsGranted]
```

## Bounded contexts and ownership

| Context           | Owns                                                                               | Public contract                                            | May consume                                          |
| ----------------- | ---------------------------------------------------------------------------------- | ---------------------------------------------------------- | ---------------------------------------------------- |
| Identity          | Account, GitHub link, authorization subject                                        | `AccountDirectory`, account lifecycle events               | None                                                 |
| Device & Sync     | Device registration, revocation, sync cursor, device credential                    | `DeviceRegistry`, sync state events                        | Identity events                                      |
| Usage             | Usage batch, claim, idempotency receipt, classification disposition                | `UsageSubmission`, usage lifecycle events                  | Device API, Ruleset read API                         |
| Progression       | XP ledger, ProgressionProfile, level and evolution eligibility                     | `ProgressionQuery`, progression events                     | Usage events, Ruleset read API                       |
| Collection        | Companion, Party, 소유권 규칙                                                      | `CollectionQuery`, party validation API, collection events | Progression events, reward events, Ruleset read API  |
| Encounter         | encounter eligibility, generation, expiration                                      | `EncounterQuery`, encounter events                         | Progression events, Collection API, Ruleset read API |
| Battle            | battle snapshot, command receipt, event stream, RNG commitment                     | `BattleCommandApi`, `BattleQueryApi`, battle events        | Collection API, Ruleset read API                     |
| Rewards & Economy | reward grant, wallet, consumable Inventory stack 및 item ledger, grant idempotency | reward events and balance query                            | Battle, quest, achievement events                    |
| Competition       | match ticket, pairing, season/rating when introduced                               | matchmaking API, competition events                        | Identity, Collection API, Battle API                 |
| Realtime          | connection/session delivery cursor only                                            | notification delivery API                                  | battle and competition events                        |
| Ruleset Catalog   | immutable ruleset versions and reference data publication                          | versioned read API                                         | None                                                 |
| Platform          | transaction, clock, encryption, outbox, HTTP security, observability adapters      | no business API                                            | None                                                 |

`roster`는 구현 시 `collection`으로 이름을 바꾸며, `matchmaking`은 PvP 외
경쟁 기능도 수용하도록 `competition`으로 확장한다. 빈 패키지를 미리 만들지
않고, 해당 context의 첫 aggregate와 공개 계약이 생기는 구현 단위에서 추가한다.

## Aggregate design and invariants

| Aggregate               | Owner             | Key invariants                                                                                                                                            |
| ----------------------- | ----------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Account                 | Identity          | GitHub provider subject는 하나의 Account에만 연결된다. 폐기된 Account는 새 세션을 만들 수 없다.                                                           |
| Device                  | Device & Sync     | Device는 한 Account에 속한다. 폐기된 Device는 claim을 제출하거나 cursor를 전진시킬 수 없다.                                                               |
| UsageBatch / UsageClaim | Usage             | `(accountId, deviceId, clientEventId)`는 한 번만 수락된다. 같은 명령 재시도는 같은 receipt를 반환한다. claim은 원시 프롬프트·응답·코드를 저장하지 않는다. |
| ProgressionProfile      | Progression       | XP ledger는 append-only다. state version이 맞는 명령만 적용한다. 과거 확정 XP는 새 ruleset으로 재계산하지 않는다.                                         |
| Companion               | Collection        | 진화는 유효한 진행 조건과 ruleset에서만 일어난다. 한 Companion은 동시에 두 Party slot에 있을 수 없다.                                                     |
| Party                   | Collection        | 슬롯 수, 소유권, 전투 중 변경 금지 규칙을 지킨다.                                                                                                         |
| Encounter               | Encounter         | 활성 encounter는 소유자·만료 시각·출처를 가진다. 종료되거나 만료된 encounter는 battle을 다시 시작할 수 없다.                                              |
| Battle                  | Battle            | 행동의 `commandId`, actor, expected turn, expected state version을 확인한다. 확정 이벤트 sequence는 증가만 한다. seed는 종료 전 공개하지 않는다.          |
| RewardGrant             | Rewards & Economy | 같은 `sourceEventId`에서 보상은 한 번만 지급한다. 잔액은 음수가 되지 않는다.                                                                              |
| StoreOffer              | Rewards & Economy | 구매는 계정의 관장 배지 tier와 활성 Companion의 최소 레벨을 모두 만족해야 한다. 배지는 관장전 승리만으로 지급된다.                                        |
| MatchTicket             | Competition       | 활성 ticket은 사용자당 하나다. ticket은 취소·매칭·만료 중 하나로 한 번만 끝난다.                                                                          |

한 명령이 여러 aggregate를 원자적으로 변경해야 한다고 가정하지 않는다. 예를 들어
`BattleFinished` 뒤 `RewardsGranted`는 별도 context의 멱등 process manager가
처리한다. 사용자에게 결과가 보이는 순서가 중요하면 Battle read model에
`rewardStatus`를 표시한다.

## Command and event contract

모든 외부 쓰기 명령은 다음 메타데이터를 가진다.

```text
commandId, accountId, deviceId?, expectedVersion?, occurredAt,
rulesetVersion?, idempotencyKey, payload
```

- `commandId`와 `idempotencyKey`는 재시도 단위를 식별한다.
- aggregate를 변경하는 명령에는 `expectedVersion`을 넣는다. usage batch처럼
  append-only 수신은 고유 키와 서버 수신 순서로 충돌을 해결한다.
- API 오류는 현재 결정대로 `409 STALE_STATE_VERSION`, `409 STALE_BATTLE_VERSION`,
  `429`, `401/403`과 cursor 기반 복구 정보를 제공한다.

도메인 이벤트는 다음 공통 envelope를 가진다.

```text
eventId, eventType, schemaVersion, occurredAt,
aggregateType, aggregateId, aggregateVersion,
causationId, correlationId, rulesetVersion?, payload
```

- `payload`에는 수신자가 필요한 최소 식별자와 결과만 넣는다.
- 원시 로그, 프롬프트, 응답, 코드, OAuth token은 event payload에 넣지 않는다.
- 이벤트 이름은 과거형으로 고정하며, 비호환 변경은 `schemaVersion`을 올리고
  새 consumer 준비가 끝난 뒤 이전 버전을 폐기한다.
- 이벤트 publication은 aggregate 상태와 같은 PostgreSQL transaction에서 기록한다.
  Spring Modulith event publication/outbox는 재시도 전달용이고, battle event stream과
  XP ledger 같은 비즈니스 원장은 각 context가 따로 소유한다.

## Consistency, recovery, and trust boundaries

### Consistency model

- 한 aggregate 내부: PostgreSQL transaction, row lock 또는 optimistic version으로 강한 일관성을 보장한다.
- context 사이: after-commit domain event와 멱등 consumer로 최종 일관성을 사용한다.
- 클라이언트: server response의 state version 또는 event cursor를 저장한다. 네트워크 실패 뒤 같은 command을 재전송하고, `409`이면 cursor 뒤 event를 받아 재시도한다.
- realtime: WebSocket은 battle event 생성 알림만 전달한다. 권위 있는 복구는 `GET /battles/{battleId}/events?after={sequence}`다.

### Usage claim trust level

로컬 우선과 원시 로그 미전송을 유지하면, 사용량은 악의적 클라이언트가 조작할 수
있는 입력이다. 따라서 초기 서버는 이를 `device-attested` claim으로 저장한다.

- 캐주얼 성장, 개인 수집, NPC 보상은 이 trust level을 사용할 수 있다.
- PvP rating, 시즌 보상, 교환 가능한 경제 재화는 `device-attested` XP를 직접
  경쟁 우위로 바꾸지 않는다.
- 경쟁 보상 정책이 필요해지면 별도 Anti-abuse context를 만들고, 제공사 검증,
  서버 완료 과제, 제한 정책 중 제품이 수용할 증명 방식을 정한다. GitHub OAuth나
  앱 서명만으로는 토큰 사용 사실을 증명하지 못한다.

### Retention and privacy

- Usage context는 30일 뒤 claim 상세를 사용자·날짜 단위 집계로 압축한다.
- XP ledger, battle event, reward grant는 감사와 재현에 필요한 기간을 별도 정책으로 보관한다.
- 사용자는 device를 폐기할 수 있고, 이후 새 claim은 거절된다. 계정 삭제와 데이터
  export는 Identity가 요청을 시작하고 각 context가 자신의 보존 정책에 따라 처리한다.

## Spring Modulith structure

각 context는 다음 구조를 따른다.

```text
com.pokeailday.<context>
├─ api/              다른 module이 호출할 command/query port
├─ events/           외부에 공개하는 immutable domain event
├─ application/      use case, transaction boundary, process manager
├─ domain/           aggregate, value object, domain service, repository port
├─ infrastructure/   jOOQ repository, HTTP adapter, event publication adapter
└─ ModuleMetadata.kt
```

- `api`와 `events`만 `@NamedInterface`로 공개한다. 나머지는 Kotlin `internal`과
  Modulith 검증으로 숨긴다.
- module은 다른 module의 jOOQ DAO, repository, entity, 테이블을 참조하지 않는다.
- 동기 호출이 필요한 경우 `api` port만 사용한다. Battle이 Party를 확인하는 경우
  Collection의 `PartyValidationApi`를 호출한다.
- 이벤트 반응 use case는 `@ApplicationModuleListener`로 시작하고, consumer별
  processed-event 기록 또는 source event unique constraint로 멱등성을 보장한다.
- `platform`에는 시간, 암호화, outbox, 관측 같은 기술 어댑터만 둔다. 게임 규칙,
  aggregate, 정책은 넣지 않는다.

### Persistence adapter rules

Battle과 이후 command context는 ResilientPOS의 aggregate 저장 방식에서 다음
원칙을 따른다. 단, 조회 구현은 Kotlin JDSL이 아니라 jOOQ를 사용한다.

- domain repository port는 `domain`에 두고, JPA entity와 Spring Data repository는
  `infrastructure.persistence.command`에만 둔다.
- command adapter는 `JpaRepository`만 주입한다. `EntityManager`, Hibernate
  `Session`, native query를 직접 주입하거나 호출하지 않는다.
- 새 aggregate는 `JpaRepository.save(Entity.from(domain))`로 영속화한다.
- 기존 aggregate는 application transaction 안에서 JPA repository로 관리 entity를
  읽고 `entity.apply(domain)`으로 상태를 반영한다. `@Version`을 사용해 경합을
  감지하고, flush 시 dirty checking이 UPDATE를 수행한다.
- query adapter는 `DSLContext`만 주입해 projection을 직접 조회한다. query adapter가
  JPA entity를 반환하거나 command adapter가 jOOQ로 상태를 변경하지 않는다.
- 단일 PostgreSQL DataSource에서 JPA와 jOOQ를 같은 Spring `@Transactional`
  경계에 참여시킨다. 이 결합은 통합 테스트로 rollback과 optimistic locking을
  검증한다.

### Intended dependency graph

```mermaid
flowchart LR
    Identity --> Device
    Device --> Usage
    Catalog --> Usage
    Catalog --> Progression
    Catalog --> Collection
    Catalog --> Encounter
    Catalog --> Battle
    Usage -. UsageClaimClassified .-> Progression
    Progression -. ProgressionAdvanced .-> Collection
    Progression -. ProgressionAdvanced .-> Encounter
    Collection --> Encounter
    Collection --> Battle
    Encounter --> Battle
    Battle -. BattleFinished .-> Rewards
    Competition --> Battle
    Battle -. battle events .-> Realtime
    Competition -. match events .-> Realtime
```

화살표는 public API 호출 또는 공개 event 소비만 뜻한다. Catalog의 reference data는
읽기 전용 public API로 접근하고, 다른 context가 Catalog table을 join하지 않는다.

## Future domain admission rules

새 도메인은 아래 질문에 모두 답할 수 있을 때 독립 context로 추가한다.

1. 이 도메인이 유일하게 변경할 상태와 불변 조건은 무엇인가?
2. 다른 도메인에 공개할 명령, 조회, 과거형 이벤트는 무엇인가?
3. 어떤 event를 소비하며, 재전달·순서 변경·중복에 어떻게 멱등적인가?
4. 개인정보와 보존 기간은 무엇인가?
5. 기존 context의 테이블을 읽지 않고 public API/event로 해결할 수 있는가?

예상되는 후속 context는 Achievement & Quest, Social Graph, Guild, Notification,
Anti-abuse, Season & Ranking이다. 이들은 Collection이나 Battle 내부를 import하지
않고 `ProgressionAdvanced`, `BattleFinished`, `RewardsGranted` 같은 공개 이벤트를
소비한다.

## Documentation and wiki impact

- Update: `docs/architecture/modulith.md` - 본 문서를 상세 설계의 기준으로 연결하고 향후 module 명칭을 반영한다.
- Update after implementation: `docs/architecture/server-and-sync.md`, `docs/architecture/battle-networking.md`, `docs/product/overview.md`, `packages/api-contracts/openapi.yaml`, Flyway migration docs.
- No current code behavior changes are made by this design-only change.

## Verification

- 문서가 현재 macOS `TrainerGame`, `LocalTokenUsageReader`, API module metadata, 현재
  개인정보·전투 문서와 모순되지 않는지 수동 대조한다.
- module을 구현할 때 `ApplicationModules.of(...).verify()`로 공개 API 밖 의존성을
  막는다.
- usage, progression, reward, battle command의 멱등성·stale version·replay는
  각 context의 integration test로 검증한다.
- battle의 event sequence와 seed reveal은 현재 battle architecture 문서의 HTTP
  recovery와 결정론적 RNG 규칙으로 검증한다.

## Unresolved product decisions

1. `device-attested` 사용량이 NPC 보상과 수집에는 어느 범위까지 영향을 줄 수 있는가?
2. PvP rating과 시즌 보상에 허용할 사용량 증명 방식은 무엇인가?
3. 계정 삭제·export와 battle replay의 보존 기간은 얼마인가?
4. Ruleset Catalog를 운영자가 관리하는 DB 데이터로 시작할지, versioned source data로 시작할지 결정한다.

## Change record

- 2026-11-03: Current app and server skeleton analysis, DDD bounded contexts, event storming, and modular monolith design drafted.
