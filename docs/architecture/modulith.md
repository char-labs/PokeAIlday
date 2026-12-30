# Spring Modulith 모듈 경계

## 후속 책임 경계 (2026-11-09)

[ADR-0002](../adr/0002-local-game-and-online-services.md)에 따라 새 온라인 경로는 계정·세이브/동기화·PvP·교환에 집중한다. 기존 서버 성장·활동 합산·NPC전 구현은 전환 전까지 보존한다. 아래 모듈/이전 이관 목표는 현존 구현 이력과 구분해 읽는다. 새 기능별 책임과 공개 계약은 [서버 구현 초안](../specs/2026-11-09-online-services-design.md)에서 제안하며 아직 모듈 코드/의존성을 변경하지 않았다.

`services/api`는 하나의 Spring Boot 배포물이지만, 패키지 최상위 경계를 Spring Modulith 애플리케이션 모듈로 검증한다. 모듈은 다른 모듈의 `internal` 구현이나 테이블에 직접 접근하지 않고, 공개 API 또는 도메인 이벤트만 사용한다.

## 현재 모듈과 목표 모듈

```text
com.pokeailday
├─ identity        GitHub OAuth·Google OIDC, 사용자, 기기, 세션
├─ gamesync        버전이 있는 계정별 게임 저장 문서와 충돌 동기화
├─ catalog         버전 고정 종·아이템·기술·전투 규칙 카탈로그
├─ usage           사용량 배치 수신·분류·멱등성
├─ progression     XP 반영·레벨·진화·게임 상태 변경
├─ roster          보유 포켓몬·파티·아이템
├─ battle          Battle Core, 관장/NPC전, 전투 이벤트
├─ matchmaking     사용자 도전장 송수신 및 수락 시 PvP 생성 요청
├─ realtime        최신 저장 버전 projection (WebSocket 전달은 후속 단계)
├─ distribution    앱 릴리스·최소 지원 build 정책
└─ platform        HTTP 보안, DB, 관측, 시간, 암호화 어댑터
```

현재 구현은 모듈 골격과 `battle` 공개 API, `catalog` 공개 카탈로그 API, `identity` 인증, `gamesync` 세이브 스냅샷·공개 이벤트 경계를 갖는다.

2026-11-05 게임 알림 기능은 `matchmaking`에 도전장 aggregate와 HTTP 송수신을 구현한다. 신뢰할 사용자 이름/계정 행 잠금은 `identity`의 공개 `AccountDirectory` 계약을 사용한다. 수락은 `gamesync`의 공개 `PvpBattleStarter` 계약으로 실전 전투를 생성한다. `gamesync`는 양측 저장과 소비 원장을 원자적으로 관리하며 `battle :: api`의 HGSS 엔진을 재사용한다. `battle`이 `gamesync` 내부 저장 타입을 참조하지 않는다. [정책](../domain/battle/pvp.md)을 참고한다.

2026-11-05 다기기 전환은 기존 `gamesync` 안에 활동 수신·범위 원장·서버 성장 계산을 통합한다.
`usage`/`progression` 패키지로의 향후 분리는 현재 구현으로 주장하지 않는다. 원장·세이브·영수증은
같은 동기 트랜잭션으로 확정하고 `GameSaveChanged` 후속 projection은 기존 영속 이벤트로 처리한다.
신규 저장 구조는 `game_activity_ranges` 하나이며 별도 encounter/battle/balance 테이블은 추가하지 않는다.
상세 경계는 [다기기 스펙](../specs/2026-11-05-multi-device-activity-design.md)을 따른다.
`gamesync`는 초기 다기기 전환을 위한 JSON 스냅샷을 소유하며, 서버 권위 게임 명령이 추가되면
각 bounded context의 저장 모델로 점진적으로 이전한다. 게임 기능을 확장할 때는 다음 설계를 기준으로 `roster`를 `collection`으로, `matchmaking`을
`competition`으로 발전시키고 `device`, `encounter`, `rewards` context를
필요한 첫 aggregate와 함께 추가한다. 빈 모듈을 미리 만들지는 않는다.

상세 bounded context, aggregate, 명령·이벤트, 신뢰 경계는
[서버 DDD와 도메인 이벤트 스토밍 설계](../specs/2026-11-03-server-ddd-event-storming-design.md)를
따른다.

## 영속성 규칙

- jOOQ 어댑터는 모듈 내부의 typed table/field 정의와 projection helper를 재사용한다. JSONB/Instant를 타입으로 매핑하고 잠금·배치·조건을 DSL로 구성한다. 공통 카탈로그 조회는 catalog 내부에서 재사용하며 테이블 정의를 다른 모듈에 공개하지 않는다. JPA 쓰기와 jOOQ 조회/이벤트 쓰기를 사용하는 기존 경계는 유지한다.

- Identity 저장소는 Spring 관리 `DSLContext`를 주입받아 typed DSL로 조회·갱신·upsert를 표현한다. 일회용 코드 소비는 `UPDATE/DELETE ... RETURNING` 단일 문장의 원자성을 유지한다. 별도 연결이나 JDBC 템플릿을 생성하지 않으며 서비스의 Spring 트랜잭션에 참여한다.

- HTTP 계층은 각 모듈의 `api/controller`, `api/request`, `api/response`로 나눈다. application service, domain model, configuration, infrastructure adapter는 해당 책임 패키지에 둔다. HTTP DTO 패키지 이동은 엔드포인트나 JSON 필드명을 바꾸지 않는다.

- Controller와 인증 Filter는 HTTP/security 변환만 담당하고 application service가 use case와 트랜잭션을 조율한다. SQL과 `JdbcTemplate`/`DSLContext` 등 데이터 접근 객체는 infrastructure persistence adapter에만 둔다. 서비스는 repository 계약으로 영속성에 접근한다.
- Kotlin 최상위 타입은 타입명과 일치하는 개별 파일에 선언한다. DTO, interface, entity를 component 파일에 함께 묶지 않는다. 소유 관계가 명확한 sealed 타입의 중첩 선언은 유지할 수 있다.

- JPA aggregate는 공통 `BaseEntity`를 상속해 `created_at`, `updated_at`, `deleted_at`을 관리한다. `id`와 낙관적 잠금 `@Version`은 엔터티가 직접 소유한다.
- 엔터티 간 JPA association과 cascade는 사용하지 않는다. 참조는 `...Id` 스칼라로 저장하고 query adapter에서 `DSLContext`로 필요한 join/projection을 만든다.
- PostgreSQL FK 제약은 두지 않는다. 참조 존재·소유권·생명주기는 use case가 검증하고 참조 ID 인덱스를 둔다.
- Hibernate soft delete는 JPA 조회에 적용된다. jOOQ 쿼리는 soft-delete 대상에 대해 `deleted_at IS NULL`을 직접 조건으로 둔다.
- 저장은 명시적 flush 없이 서비스 트랜잭션 커밋에 맡긴다. 응답에 필요한 `updatedAt`은 저장 전에 마이크로초 정밀도로 확정하고 BaseEntity 콜백이 해당 값을 유지한다. 그 외 갱신은 lifecycle callback이 시간을 자동 부여한다. `createdAt`의 Hibernate 생성과 soft delete는 유지한다. 새 game save의 nullable `@Version`으로 persist/기존 갱신을 구분한다.
- game save와 command receipt는 동일 소유자 advisory transaction lock 아래에서 버전·멱등성을 검증한다. 일회용 로그인 코드와 refresh token은 조건부 원자 갱신으로 중복 소비를 차단한다.

## 의존성 규칙

```text
identity ─┐
usage ───┼─→ progression ─→ roster
          └────────────────→ battle ← matchmaking
realtime ───────────────────────────→ battle 이벤트만 구독
platform은 기술 어댑터이며 도메인 모듈을 직접 호출하지 않는다.
```

- `usage`는 XP를 직접 변경하지 않고 `UsageAccepted` 이벤트를 발행한다.
- `progression`만 XP·레벨·진화·게임 상태를 변경한다.
- `battle`만 전투 상태, 난수, 보상 확정을 변경한다.
- `matchmaking`의 향후 매칭·전투 생성은 공개 Battle API를 사용해야 한다. 현재 구현된 도전장 수락은 전투를 생성하지 않는다.
- `realtime`은 이벤트를 전달할 뿐 전투 규칙이나 상태를 변경하지 않는다.

## 검증·테스트·문서화

- Kotlin 모듈 루트와 공개 계약 패키지의 `@PackageInfo` 마커에 `@ApplicationModule`/`@NamedInterface`를 선언한다. Java package-info와 중복 선언하지 않는다. 10개 모듈의 CLOSED 상태와 공개 계약 4개를 테스트로 확인한다.
- 운영 코드뿐 아니라 모듈 소속 테스트까지 명시적으로 포함한 경계 검사를 실행한다. 다른 모듈의 내부 상태를 의도적으로 검증하는 통합·아키텍처 테스트는 `com.pokeaildaytests`에 두어 운영 모듈로 오인되지 않게 한다. 테스트를 위해 내부 API를 공개하거나 검사를 제외하지 않는다.

- 애플리케이션 루트에 `@Modulithic`을 둔다.
- `ApplicationModules.of(...).verify()`를 아키텍처 테스트로 실행한다.
- 각 모듈은 `@ApplicationModuleTest`로 단독 부팅 테스트를 제공한다.
- 모듈 간 비동기 이벤트는 영속 publication/outbox를 사용해 재시작과 재시도를 견딘다.
- 저장 변경은 `gamesync :: events`의 불변 `GameSaveChanged`를 발행한다. `realtime`의 `@ApplicationModuleListener`는 커밋 후 독립 트랜잭션으로 최신 저장 버전 projection만 갱신한다. 원본 저장·명령 receipt·보상은 동기 원자성을 유지한다. WebSocket 알림 API는 아직 제공하지 않는다.
- `spring-modulith-starter-jpa` publication registry를 Flyway로 관리한다. 완료 기록은 DELETE, 실패는 횟수·최소 대기 시간·배치 제한을 두고 재처리하며 오래 멈춘 publication은 staleness 설정으로 복구 대상으로 전환한다. 소비자는 중복과 역순에 안전해야 한다. 운영 절차는 [module-events](../operations/module-events.md)를 따른다.
- Spring Modulith의 모듈 다이어그램과 캔버스 문서는 CI에서 생성해 `docs/generated/`에 게시한다.

## 확장 원칙

성능 때문에 realtime을 분리하더라도 `battle`의 공개 이벤트 계약과 상태 권위는 유지한다. 따라서 gateway·Redis를 추가해도 전투 규칙이나 PostgreSQL 이벤트 저장소를 재작성하지 않는다.

## 공개 계약과 타입 참조 검증

`catalog.api`는 `@NamedInterface("api")`로 공개하며, `gamesync`는 `catalog :: api`에만 의존한다. 내부 구현 패키지를 공개하거나 모듈을 OPEN으로 변경하지 않는다. Kotlin 운영·테스트 코드의 타입 참조는 명시적 import를 사용한다. 전체 패키지 경로를 타입 위치에 직접 작성하는 패턴은 `ApiSourceArchitectureTests`에서 차단하며, 실제 모듈 경계는 `ModulithArchitectureTests`로 검증한다.
