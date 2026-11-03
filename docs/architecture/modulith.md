# Spring Modulith 모듈 경계

`services/api`는 하나의 Spring Boot 배포물이지만, 패키지 최상위 경계를 Spring Modulith 애플리케이션 모듈로 검증한다. 모듈은 다른 모듈의 `internal` 구현이나 테이블에 직접 접근하지 않고, 공개 API 또는 도메인 이벤트만 사용한다.

## 현재 모듈과 목표 모듈

```text
com.pokeailday
├─ identity        GitHub OAuth, 사용자, 기기, 세션
├─ gamesync        버전이 있는 계정별 게임 저장 문서와 충돌 동기화
├─ usage           사용량 배치 수신·분류·멱등성
├─ progression     XP 반영·레벨·진화·게임 상태 변경
├─ roster          보유 포켓몬·파티·아이템
├─ battle          Battle Core, 관장/NPC전, 전투 이벤트
├─ matchmaking     PvP 대기열·매치 생성
├─ realtime        WebSocket 세션·이벤트 전달·폴백 메타데이터
└─ platform        HTTP 보안, DB, 관측, 시간, 암호화 어댑터
```

현재 구현은 모듈 골격과 `battle` 공개 API, `identity` 인증, `gamesync` 세이브 스냅샷 경계를 갖는다.
`gamesync`는 초기 다기기 전환을 위한 JSON 스냅샷을 소유하며, 서버 권위 게임 명령이 추가되면
각 bounded context의 저장 모델로 점진적으로 이전한다. 게임 기능을 확장할 때는 다음 설계를 기준으로 `roster`를 `collection`으로, `matchmaking`을
`competition`으로 발전시키고 `device`, `encounter`, `rewards`, `catalog` context를
필요한 첫 aggregate와 함께 추가한다. 빈 모듈을 미리 만들지는 않는다.

상세 bounded context, aggregate, 명령·이벤트, 신뢰 경계는
[서버 DDD와 도메인 이벤트 스토밍 설계](../specs/2026-11-03-server-ddd-event-storming-design.md)를
따른다.

## 영속성 규칙

- JPA aggregate는 공통 `BaseEntity`를 상속해 `created_at`, `updated_at`, `deleted_at`을 관리한다. `id`와 낙관적 잠금 `@Version`은 엔터티가 직접 소유한다.
- 엔터티 간 JPA association과 cascade는 사용하지 않는다. 참조는 `...Id` 스칼라로 저장하고 query adapter에서 `DSLContext`로 필요한 join/projection을 만든다.
- PostgreSQL FK 제약은 두지 않는다. 참조 존재·소유권·생명주기는 use case가 검증하고 참조 ID 인덱스를 둔다.
- Hibernate soft delete는 JPA 조회에 적용된다. jOOQ 쿼리는 soft-delete 대상에 대해 `deleted_at IS NULL`을 직접 조건으로 둔다.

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
- `matchmaking`은 매치를 만든 뒤 공개 Battle API로만 전투를 생성한다.
- `realtime`은 이벤트를 전달할 뿐 전투 규칙이나 상태를 변경하지 않는다.

## 검증·테스트·문서화

- 애플리케이션 루트에 `@Modulithic`을 둔다.
- `ApplicationModules.of(...).verify()`를 아키텍처 테스트로 실행한다.
- 각 모듈은 `@ApplicationModuleTest`로 단독 부팅 테스트를 제공한다.
- 모듈 간 비동기 이벤트는 영속 publication/outbox를 사용해 재시작과 재시도를 견딘다.
- Spring Modulith의 모듈 다이어그램과 캔버스 문서는 CI에서 생성해 `docs/generated/`에 게시한다.

## 확장 원칙

성능 때문에 realtime을 분리하더라도 `battle`의 공개 이벤트 계약과 상태 권위는 유지한다. 따라서 gateway·Redis를 추가해도 전투 규칙이나 PostgreSQL 이벤트 저장소를 재작성하지 않는다.
