# ADR-0001: Kotlin/JVM 25 Spring Modulith 모놀리스로 시작

2026-11-09: [ADR-0002](0002-local-game-and-online-services.md)가 게임 규칙의 서버 이관 목표를 부분 대체한다. 아래 플랫폼 선택은 유지하며 NPC/관장전 서버 이관과 초기 WebSocket 필요성은 새 온라인 설계의 목표로 취급하지 않는다. 기존 결정의 근거/이력은 보존한다.

**상태:** 승인됨  
**일자:** 2026-11-02

## 결정

API는 Kotlin/JVM 25 + Spring Boot MVC + Spring Modulith, virtual threads, PostgreSQL, jOOQ, Flyway로 구성한다. 동기화·관장전·초기 PvP WebSocket은 하나의 배포 가능한 서비스로 시작한다.

## 근거

- 인증, 트랜잭션, 멱등 명령, 전투 상태의 운영 안전성이 핵심이다.
- 1,000 CCU의 턴제 전투는 별도 실시간 서비스가 필수일 만큼의 명령 처리량이 아니다.
- 단일 배포는 Railway 비용과 장애·배포·디버깅 복잡도를 낮추고, Spring Modulith는 내부 도메인 경계를 검증한다.
- WebSocket 실패는 HTTP 이벤트 복구로 해결하므로 연결 영속성에 의존하지 않는다.

## 결과

- Redis와 WebFlux gateway는 명시한 성능/가용성 기준을 넘을 때까지 미룬다.
- Battle Core는 순수 Kotlin으로 유지해 나중에 별도 서비스로 이동할 수 있게 한다.
- 가상 스레드는 JDK 25에서 활성화하되, pinned virtual thread와 scheduler 생명주기를 JFR과 부하 시험으로 검증한다.
