# 타입 기반 게임 상태

세이브 API와 게임 처리 코드는 Kotlin 스냅샷 타입을 사용한다. PostgreSQL JSONB 저장과 schemaVersion 1은 유지하며, JSON 트리 탐색을 도메인 모델처럼 사용하는 방식은 제거했다. 이 변경은 테이블 정규화나 게임 규칙 변경이 아니다.

## 선택형 클라우드 저장 (2026-12-23)

[현재 온라인 명세](../specs/2026-12-23-offline-first-services.md)의 `/v1/cloud/save`는 `CloudSaveRequest`와 `CloudSaveResponse`를 사용한다. 게임 상태는 `CloudState`, 개체는 `CloudMember`로 표현한다. 기존 서버 판정용 `GameSaveState`와 독립적이다. 두 형식 모두 `schemaVersion`이 1이지만 서로 바꿔 쓸 수 없다.

- macOS `CloudSnapshot`과 서버 `CloudSaveValidator`가 허용한 게임 필드만 동기화한다. `SnapshotValue`의 호환성 보존으로 전송 범위를 넓히지 않는다. JSON 구조와 크기는 직렬화 경계에서 확인하고 게임 규칙은 타입을 통해 적용한다.
- 계정 행을 잠근 뒤 `CloudSaveRepository`가 jOOQ로 PostgreSQL `cloud_save_versions`에 새 버전을 추가한다. 새 저장과 보관 한도 적용은 같은 트랜잭션이다. 오래된 버전으로 최신 상태를 덮어쓰지 않는다.
- 온라인 대전에는 별도 참가 복사본을 만든다. 서버 카탈로그로 확인할 수 없는 개체는 참가를 거절하고 로컬 모험은 유지한다. 교환은 양쪽 버전과 소유권을 검증한 후 같은 트랜잭션에서 양쪽 저장을 갱신한다. 활성화 조건은 [서버와 동기화](server-and-sync.md)를 따른다.

## 기존 서버 판정 저장의 경계와 책임

| 위치                                         | 역할                                                                              |
| -------------------------------------------- | --------------------------------------------------------------------------------- |
| `gamesync/domain/snapshot`                   | `GameSaveState`, 포켓몬·진행·기술·개체값·학습·보관함·조우·전투·배지의 명시적 타입 |
| `gamesync/api/request/SaveWriteRequest`      | 타입이 있는 세이브 입력                                                           |
| `gamesync/api/response/GameSaveResponse`     | 타입이 있는 세이브 응답                                                           |
| `gamesync/api/response/BattlePresentation`   | 전투 전 포켓몬 스냅샷과 응답 전용 연출 이벤트                                     |
| `gamesync/application`                       | 타입의 속성으로 저장 검증·회복·기술 학습·전투·명령 처리                           |
| `gamesync/infrastructure/serialization`      | Jackson 직렬화, 복사, 구조 검증, 기존 보관함 표현 변환                            |
| `gamesync/infrastructure/GameSaveRepository` | jOOQ 조회·잠금, JPA 쓰기, JSONB 경계                                              |

이 스냅샷들은 기존 클라이언트 저장 계약을 표현하는 타입이며 JPA 엔티티가 아니다. 전투 엔진의 순수 계산 모델도 별도로 유지한다. 스냅샷 매핑용 Jackson 어노테이션은 있으나 게임 로직이 `JsonNode`, `ObjectNode`, `ObjectMapper` 또는 `.path(...)`에 의존하지 않는다. 구조 회귀 검사는 `GameStateArchitectureTest`가 담당한다.

## 세이브 호환성

- HTTP의 `state`, `pokemon`, `moves`, `inventory`, `battle` 등 기존 필드 이름을 유지한다.
- Swift 기준 2001년 epoch의 숫자 날짜를 유지한다. 날짜를 문자열이나 Unix epoch로 바꾸지 않는다.
- 입력 보관함은 기존 교대 배열 `{"stacks":["potion",2]}`과 객체 `{"stacks":{"potion":2}}`를 읽는다. 출력은 Swift가 사용하는 교대 배열이다.
- 타입에서 알지 못하는 필드는 `SnapshotValue`가 불투명한 호환성 값으로 보존한다. 게임 정책 분기에 사용하지 않으며, 루트·포켓몬·진행·기술·보관함 등 유지되는 객체의 저장·명령·복사 과정에서 함께 보존한다.
- 기존에 생략된 기본값 필드가 출력에 추가되거나 알려진 optional null이 생략될 수 있다. JSON 텍스트의 바이트 동일성은 계약이 아니다. 알 수 없는 null 필드는 보존한다.
- 의도적인 기술 학습·파티 교체 등은 기존 정책대로 상태를 변경한다. 보존 정책이 도메인 액션으로 제거된 객체까지 되살리는 것은 아니다.
- Kotlin 생성자 기본값과 null 처리를 일관되게 적용하기 위해 Jackson Kotlin 모듈을 명시적으로 사용한다.

## 검증과 상태 보호

세이브 입력과 영속화 경계에서 포켓몬 ID·레벨·HP, 기술 PP, 개체값·계산 스탯, 중복 파티 ID, 소유하지 않은 대표 펫, 음수 카운터와 잘못된 날짜 등을 검사한다. null 컬렉션 원소, 홀수 길이 보관함 배열, 중복 아이템 키, 정수가 아닌 수량도 거부한다. 잘못된 기존 DB 자료를 기본값으로 조용히 보정하지 않는다.

서버 권위 세이브의 잔액·보관함·파티·HP·개체값·기술 학습 등 기존 보호 규칙은 타입 비교로 수행한다. 추가 호환성 필드도 값 동등성에 포함되므로 보호 대상 객체의 변경을 비교할 때 누락되지 않는다. 기존 XP·진행 전환 정책은 별도 변경하지 않았다.

## 트랜잭션·복사·재시도

명령 실행 전 세이브를 복사하고, 전투 연출용 포켓몬은 다시 독립 복사한다. 따라서 실제 HP·기술을 변경해도 전투 전 연출 스냅샷이나 이전 상태가 함께 변하지 않는다.

명령 결과와 영수증은 기존 동기 트랜잭션에 저장한다. 로컬 ReentrantLock, DB advisory/행 잠금, 버전 충돌, JPA 커밋 시 쓰기, after-commit 모듈 이벤트 구조는 유지한다. 명시적 flush는 추가하지 않았다.

기존 영수증의 요청은 역직렬화한 명령 값으로 비교한다. JSON 필드 순서나 optional 필드 생략 차이는 동일 명령의 재시도를 차단하지 않지만, 같은 명령 ID의 실제 인자가 바뀌면 기존처럼 거부한다.

## 검증 기록

2026-11-04 전체 API 테스트 83개가 실패·오류·스킵 없이 통과했다. 기존 구매·포획·회복·학습·전투·동시 저장·중복 명령·이벤트·모듈 경계 테스트에 다음 회귀 검증을 추가했다.

- 추가 필드와 null의 왕복 보존 및 독립 복사.
- 보관함 두 입력 표현과 Swift 출력 표현.
- 잘못된 값·null 컬렉션 원소 거부.
- 요청 상태의 실제 Kotlin 타입과 스키마 버전 유지.
- 기존 영수증의 필드 순서 차이와 변경된 인자 구분.
- 실제 구매·영수증 재시도 후 추가 필드 보존.
- HTTP 계약·애플리케이션·도메인의 동적 JSON 트리 재유입 방지.

테스트 결과 디렉터리는 다른 세션과 충돌하지 않도록 임시 경로로 분리했다. 앱을 직접 실행하거나 서버를 배포하지 않았다. 이전의 유효한 세이브·테스트 자료를 기준으로 검증했으며, 모든 외부 세이브 파일을 수집해 검증한 것은 아니다.

관련 문서: [설계 스펙](../specs/2026-11-04-typed-game-state.md), [구현 계획](../plans/2026-11-04-typed-game-state.md), [서버·동기화](server-and-sync.md), [API 계약](../../packages/api-contracts/openapi.yaml).
