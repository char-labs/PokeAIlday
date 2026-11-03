# BaseEntity와 ID 기반 영속성 관계 설계

> Status: Implementing
> Owner: PokeAIlday
> Last verified against code: 2026-11-03 (design baseline)
> Related plan: `../plans/2026-11-03-base-entity-and-id-relations-implementation.md`

## Intent

서버 JPA 엔터티의 생성·수정·soft-delete 시각을 일관되게 관리하고, ORM 객체 그래프와 연관관계 cascade에 도메인 동작이 묶이지 않도록 한다. 조회는 명시적인 ID 조건으로 작성해 테이블 간 결합과 로딩 시점을 호출부에서 제어한다.

## Scope

### In scope

- 공통 `BaseEntity`와 Hibernate timestamp soft delete.
- ID를 저장 전에 생성하는 엔터티의 PK·감사 필드 설계.
- `ManyToOne`, `OneToMany`, `ManyToMany` ORM 매핑 제거.
- 현재 `BattleEntity`, `BattleEventEntity`, `BattleCommandReceiptEntity` 영속성 경계 적용.
- 기존 및 신규 마이그레이션에서 DB FK 제약을 사용하지 않는 정책.
- ID 기반 조인 조회, 인덱스, 애플리케이션 계층 무결성 검증 규칙.

### Out of scope

- 도메인 Aggregate/Bounded Context 재설계.
- 도메인 규칙이나 API 계약 변경.
- 과거 게임 이벤트의 의미를 재작성하거나 hard-delete 보존 기간을 새로 정하는 것.
- 과거 개발 migration 이력을 보존하는 것. 현재 초기 개발 스키마를 새 데이터베이스용 단일 V1 기준선으로 재구성한다.

## Evidence and decisions

| Statement | Kind | Evidence or approver |
| --- | --- | --- |
| 서버는 PostgreSQL, Spring Data JPA/Hibernate, jOOQ, Flyway를 사용한다. | Current fact | `services/api/build.gradle.kts`, `docs/adr/0001-server-platform.md` |
| 현재 JPA 연관 매핑은 `BattleEntity`와 그 이벤트/명령 기록에만 있다. | Current fact | `services/api/src/main/kotlin/com/pokeailday/battle/infrastructure/persistence/command/BattleEntity.kt` |
| 현재 DB migration은 서비스, 전투, 규칙 seed, 계정/세이브 스키마로 나뉘어 있다. | Current fact | 이전 `database/migrations/V1`–`V4` 파일 |
| ResilientPOS `BaseEntity`는 ID·version 없이 `createdAt`, `updatedAt`, `deletedAt`만 제공하고 timestamp soft delete를 사용한다. | Reference pattern | Obsidian `ResilientPOS/rules/domain-modeling-kotlin.md` 및 `wiki/current-state.md` |
| ID 값은 객체 관계 매핑 없이 저장하고 조회 쿼리에서 명시적으로 join한다. | Proposed decision | 사용자 요청 |
| DB FK 제약도 제거하고 무결성은 애플리케이션/조회 정책으로 보장한다. | Proposed decision | “FK 제약을 받지 않도록 ID 값으로 join” 요청의 해석. 구현 전 승인 필요 |

## Proposed design

### 1. BaseEntity

`platform.persistence.BaseEntity`를 JPA `@MappedSuperclass`로 둔다. 다음 필드만 공통 제공한다.

| Kotlin property | Database column | Policy |
| --- | --- | --- |
| `createdAt: Instant` | `created_at timestamptz not null` | Hibernate `@CreationTimestamp`, VM source |
| `updatedAt: Instant` | `updated_at timestamptz not null` | Hibernate `@UpdateTimestamp`, VM source |
| `deletedAt: Instant?` | `deleted_at timestamptz null` | Hibernate `@SoftDelete(strategy = TIMESTAMP)` 또는 버전에서 지원하는 동등 매핑 |

- `id`는 공통 베이스에 두지 않는다. 각 엔터티가 도메인 ID 타입과 생성 방식을 명시한다.
- `@Version`은 공통화하지 않는다. 동시 변경 제어가 필요한 aggregate root만 직접 선언한다.
- JPA callback, 커스텀 `delete()`/`restore()`, 별도 `active` 플래그를 만들지 않는다.
- 일반 JPA 조회는 soft-deleted 행을 자동 제외한다. 감사/복구용 조회는 명시적 native/jOOQ query 등 제한된 경로로만 허용하고, 각 호출의 의도를 드러낸다.
- created/updated 시각은 앱 시각, deleted 시각은 Hibernate의 timestamp soft-delete 지원을 사용한다. Hibernate 버전이 timestamp soft delete와 optimistic locking 조합을 안전하게 지원하는지 통합 테스트로 확인한다.

### 2. ID-only persistence relationships

- JPA 엔터티 필드에 다른 엔터티 객체를 보관하지 않는다. 관계는 `ownerId`, `battleId`, `rulesetVersion`처럼 식별자 스칼라로 표현한다.
- `@ManyToOne`, `@OneToMany`, `@ManyToMany`, `@JoinColumn`, ORM cascade/orphan removal을 제거한다.
- 연관 데이터를 함께 읽을 때는 jOOQ 조회에서 `ON child.battle_id = battle.id`처럼 join 조건을 명시하고 DTO/projection으로 반환한다. 쓰기 adapter는 필요한 행을 각 repository로 저장한다.
- 일대다 자식 삭제/정리는 aggregate/application service가 명시적으로 수행한다. JPA cascade에 기대지 않는다.
- 다대다 관계는 join table에 양쪽 ID를 저장하되, 양쪽 entity collection을 매핑하지 않는다.
- PostgreSQL 물리 FK constraint와 `ON DELETE CASCADE`는 두지 않는다. 참조 ID 컬럼은 not null/형식 제약 및 인덱스를 둘 수 있다.
- 참조 존재 여부, owner 일치, soft-deleted parent 참조 가능 여부는 애플리케이션 use case가 결정적으로 검증한다. 경쟁 조건에 민감한 중복은 unique constraint나 idempotency key로 보호한다.
- 필요한 join/참조 조회에 인덱스를 둔다. 물리 FK가 없으므로 삭제된/유실된 부모 ID를 찾는 orphan 진단 쿼리를 운영 점검에 포함한다.

### 3. Battle persistence example

- `BattleEntity`는 `BaseEntity`를 상속하고 `id`, `ownerId`, ruleset 식별자, battle snapshot, state version, 그리고 필요한 경우 `@Version`을 소유한다.
- `BattleEventEntity`와 `BattleCommandReceiptEntity`는 부모 객체 대신 `battleId`를 저장한다. `battle_events` 및 `battle_command_receipts`는 BaseEntity 상속 여부를 보존 정책에 맞춰 정한다. (초안 기본: immutable append-only event와 receipt는 삭제하지 않으므로 공통 soft delete 제외, 생성 시각만 유지.)
- 이벤트/receipt 조회는 `battle_id` 값으로 필터링한다. battle 화면 projection은 명시적인 SQL/jOOQ join을 사용한다.
- Battle 삭제는 기본적으로 soft delete한다. 자식 이력도 유지한다. hard-delete/retention은 별도 보존 정책을 승인하기 전 도입하지 않는다.

### 4. Migration and compatibility

- 현재 스키마를 새 데이터베이스에 적용할 `V1__initial_schema.sql` 하나로 구성한다. 테이블, 인덱스, 규칙 seed를 포함한다.
- 이전 V1–V4 이력이 있는 개발 DB에는 적용하지 않는다. 해당 DB는 재생성해야 한다.
- 현재 초기 개발 단계에만 migration reset을 허용한다. 운영 배포가 시작되면 V1은 고정하고 forward migration만 추가한다.
- Account 삭제 use case는 FK cascade가 없으므로 데이터 보존/익명화 정책을 설계한 뒤 관련 데이터를 명시적으로 처리한다.

## Consequences and trade-offs

- 장점: ORM 객체 그래프, eager loading, cascade, 숨은 쿼리에 덜 의존하고 조회가 명시적이다. 엔터티의 soft-delete/audit 열이 일정해진다.
- 비용: 참조 무결성은 코드와 점검에 의존한다. 각 삭제/소유권 경로에서 검증·정리·orphan 정책을 직접 구현해야 한다.
- `@SoftDelete(TIMESTAMP)`의 실제 Hibernate 버전 호환성과 `@Version` row-count 동작은 문서만으로 가정하지 않고 통합 테스트로 확인한다.
- 모듈별 테이블 소유권은 유지한다. ID-only는 모듈 경계가 사라진다는 뜻이 아니며 다른 모듈 테이블을 임의 조회할 권한을 주지 않는다.

## Acceptance criteria

- 공통 BaseEntity 필드가 `created_at`, `updated_at`, `deleted_at`으로 매핑되고 ID/version은 포함하지 않는다.
- 일반 조회에서 soft-deleted row가 제외되고, 삭제 시 `deleted_at`이 설정되며 복원/재조회 정책이 명시된다.
- JPA 코드에서 엔터티 간 association annotation과 cascade가 없다.
- 참조 ID로 저장하고 jOOQ/SQL join으로 읽는 경로가 테스트된다.
- 단일 V1 신규 schema에 물리 FK가 없고 참조 ID 조회 인덱스가 정의된다.
- 계정 삭제, soft-deleted parent와 child, orphan row, 중복 명령, 낙관적 잠금의 동작이 검증된다.
- 영향 받은 스키마·영속성 문서를 같은 변경에서 갱신한다.

## Decisions made for implementation

1. ORM 관계와 PostgreSQL 물리 FK를 모두 제거한다. 참조 ID의 소유권·존재 검사는 각 use case가 수행한다.
2. 현재 JPA aggregate인 `battles`에만 `deleted_at`을 적용한다. OAuth state/login code/세션은 기존 만료·소비·폐기 시각을 유지한다.
3. 현재 초기 개발 스키마를 하나의 V1로 통합하고 이후 migration 파일을 제거한다. 기존 개발 DB는 재생성한다.
4. Account 데이터 삭제 시 보존·익명화·물리 삭제는 후속 개인정보 정책에서 정한다. 현재 세이브 API에는 계정 삭제 기능이 없다.
5. `@SoftDelete(TIMESTAMP)`과 `@Version` 동작은 API 컴파일 및 통합 검증 후 스펙을 Verified로 바꾼다.

## Documentation impact

- Update `docs/architecture/modulith.md` and `docs/architecture/server-and-sync.md` with persistence ownership, soft delete, FK-free reference rules.
- Add a persistence policy section to `docs/domain/` or `docs/operations/` only if it remains reusable beyond this implementation.
- Do not update API product behavior unless account deletion semantics require a user-visible change.

## Verification

- JPA integration test: persist, update timestamps, soft-delete, default filtering, and audit lookup behavior.
- `@Version` integration test: stale update/delete reliably fails under the selected Hibernate version.
- Repository/query integration test: `battleId`-only rows join into expected projections; no lazy/eager association loads.
- Flyway migration tests: fresh schema and upgrade from current schema succeed; catalog query confirms intended FK absence and indexes.
- Architecture test: no relationship annotations or entity references in persistence entities.
- Explicitly test account deletion / child lifecycle after cascade removal.
