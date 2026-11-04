# Deprecated API 점검 · 2026-11-04

## 범위와 수정

운영·테스트 소스 전체를 대상으로 API의 clean 컴파일 경고, macOS 빌드·테스트, 웹 빌드 및 소스 검색을 점검한다. 제품 동작이나 도메인 정책을 변경하지 않는 유지보수 작업이다.

| 대상                                           | 발견 건수 | 변경                                                |
| ---------------------------------------------- | --------: | --------------------------------------------------- |
| Jackson `JsonNode.asText()` 및 기본값 오버로드 |        43 | `asString()` 및 동일 기본값 오버로드                |
| Spring `HttpStatus.UNPROCESSABLE_ENTITY`       |         7 | `UNPROCESSABLE_CONTENT` (HTTP 422 유지)             |
| Testcontainers 구형 PostgreSQL 컨테이너        |        11 | `org.testcontainers.postgresql.PostgreSQLContainer` |

Jackson의 설치된 소스에서 이전 메서드가 새 메서드에 직접 위임함을 확인했다. null·누락 값 처리 및 기본값 인자를 그대로 보존한다. PostgreSQL 이미지 `postgres:18-alpine` 및 연결 설정도 유지한다. 경고 억제 어노테이션으로 숨기지 않는다.

타입 기반 세이브 전환 후의 전체 API 검증은 [타입 기반 게임 상태](../architecture/typed-game-state.md)의 83개 테스트 기록을 따른다.

## 근거

- [Jackson JsonNode 공식 소스](https://github.com/FasterXML/jackson-databind/blob/3.1/src/main/java/tools/jackson/databind/JsonNode.java)
- [Spring HttpStatus 공식 API](https://docs.spring.io/spring-framework/docs/current/javadoc-api/org/springframework/http/HttpStatus.html)
- [Testcontainers 2.0.3 구형 클래스의 대체 안내](https://github.com/testcontainers/testcontainers-java/blob/2.0.3/modules/postgresql/src/main/java/org/testcontainers/containers/PostgreSQLContainer.java)

## 검증

- 최초 API 운영·테스트 clean 컴파일에서 deprecated 경고 61건을 수집했다.
- 수정 후 API 운영·테스트 소스 재컴파일: 소스 deprecated 경고 0건. 불필요한 `!!`에 관한 기존 경고 3건은 이번 수정 범위에서 제외했다.
- `make api-lint`: 통과.
- `make api-test`: 타입 기반 세이브 전환 전 22개 suite, 75개 테스트 통과, 실패·오류·건너뜀 0건. PostgreSQL 통합·동시성·정합성 및 Modulith 경계 검증을 포함한다.
- `make macos-test`: 62개 테스트 통과.
- 별도 DerivedData를 사용한 macOS arm64 전체 소스 빌드: 통과, deprecated 경고 없음. 펫 앱은 실행하지 않았다.
- `make web-build`: Next.js·TypeScript 프로덕션 빌드 통과, deprecated 경고 없음.
- 소스 검색에서 구형 호출, deprecation 억제, 자체 deprecated 선언 잔존 없음.
- `make layout-check`, `git diff --check`: 통과.

ktlint 내부 Kotlin 파서의 `sun.misc.Unsafe::objectFieldOffset` 사용에 따른 JDK 경고는 도구 의존성 내부에서 발생한다. 프로젝트 소스의 deprecated API 사용과 구분하며, 이를 숨기기 위한 JVM 옵션이나 검증되지 않은 파서 버전 변경은 적용하지 않는다.

Xcode의 AppIntents 메타데이터 추출 생략 안내와 기본 destination의 복수 아키텍처 안내 역시 deprecated 소스 경고가 아니다.
