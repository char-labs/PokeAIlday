# PokeAIlday 모노레포·서버 플랫폼 설계

## 의도

PokeAIlday는 Claude Code와 Codex CLI의 로컬 토큰 사용량을 XP로 전환하는 개발자 대상 macOS 데스크톱 펫이다. 프롬프트, 응답, 소스 코드, 원시 CLI 로그는 서버로 보내지 않는다.

Swift 앱, 웹, 서버, 배포 설정, 계약과 문서를 하나의 모노레포로 관리한다. 첫 공개는 로컬 우선 앱과 정적 랜딩이며 계정·동기화·온라인 전투는 후속 릴리스다.

## 확정한 기술 선택

| 영역 | 선택 |
| --- | --- |
| macOS | Swift + SwiftUI/AppKit + Tuist |
| 웹 | Next.js + TypeScript, Vercel 정적 배포 |
| API | Kotlin/JVM 25 + Spring Boot MVC + Spring Modulith + virtual threads |
| 인증 | Spring Security GitHub OAuth |
| DB | PostgreSQL + jOOQ + Flyway |
| 계약 | OpenAPI |
| 호스팅 | 로컬 ARM에서 검증 후 무료 인스턴스 검토 |

## 목표와 제약

- 동기화 서비스: DAU 50,000, 사용자·기기당 하루 최대 10개 변경 배치.
- PvP 베타: 동시 접속 1,000명, 최대 500개 동시 전투, 턴당 60초.
- 서버는 XP·전투·보상을 권위 있게 확정한다.
- 모든 쓰기 명령은 멱등 키와 상태 버전으로 재시도·경합을 처리한다.
- 일반 앱 사용자는 지속 연결을 만들지 않고 전투 화면에서만 WebSocket을 연다.
- 원시 이벤트는 30일 뒤 일별 집계로 압축한다.
- 초기에는 Redis, 별도 realtime gateway, 마이크로서비스, 읽기 복제본을 만들지 않는다.
- 서비스 내부는 Spring Modulith의 검증 가능한 애플리케이션 모듈로 분리한다.

## 모노레포 구조

```text
apps/macos                 Swift + Tuist 데스크톱 앱
apps/web                   Next.js 정적 랜딩
services/api               Kotlin Spring Boot 애플리케이션
packages/api-contracts     OpenAPI 원본과 생성/검증 설정
database/migrations         Flyway SQL 마이그레이션
infra/arm                  로컬 ARM 실행·검증 설정
docs/                      제품·도메인·아키텍처·운영 문서
```

Node 도구는 `pnpm workspace`로 관리한다. Swift/Tuist와 Gradle은 각자 빌드 도구를 유지하며, 루트 CI는 변경된 영역만 검증한다. API는 JDK 25로 실행하고 Kotlin의 `jvmTarget`과 Java toolchain을 25로 일치시킨다.

## 동기화와 전투

- 로컬 앱은 즉시 상태를 갱신하고 서버 장애가 XP 표시를 막지 않는다.
- 동기화는 원시 로그가 아닌 집계된 `usage_event` 배치만 전송한다.
- `(user_id, device_id, event_id)` 고유 제약과 트랜잭션으로 중복 XP를 막는다.
- 관장/NPC전과 PvP는 같은 순수 Kotlin Battle Core를 사용한다.
- 전투 행동은 HTTP 명령으로 제출하고 WebSocket은 결과 알림에만 사용한다.
- WebSocket 단절 시 마지막 이벤트 순번 이후의 이벤트를 HTTP로 복구한다.
- 전투 난수는 서버가 생성·커밋한 비밀 시드에서 결정론적으로 도출하며 전투 종료 뒤 시드를 공개해 결과를 검증한다.

## 시작 사양과 확장

동기화/관장전 단계에서는 Spring Boot와 PostgreSQL을 각각 단일 인스턴스로 시작한다. PvP 베타에서는 같은 Spring Boot 서비스의 raw WebSocket을 활성화한다. 1,000 CCU 부하 시험이 p95·메모리·DB 대기 목표를 넘길 때만 WebFlux gateway와 Redis Pub/Sub를 분리한다.

| 단계 | 예산 목표 |
| --- | ---: |
| 동기화·관장전 | soft $25 / hard $30 |
| PvP 베타 1,000 CCU | soft $35 / hard $45 |
| 분리·이중화 | 별도 재산정 |

## 비목표

- 첫 공개에 로그인, 동기화, 소셜, PvP를 넣지 않는다.
- DMG·이미지·원시 로그를 API 서버에서 저장·전송하지 않는다.
- 1,000 CCU를 다중 리전 고가용성이나 1,000 동시 전투로 해석하지 않는다.
- Pokerogue의 코드·데이터·문서를 복사하거나 파생 구현하지 않는다. 난수 커밋과 재현 가능한 전투라는 일반 원칙만 독립 구현한다.

## 검증 기준

- 기존 macOS 빌드·테스트가 모노레포 전환 뒤에도 통과한다.
- API 명령 재전송이 XP·보상·전투 행동을 중복 적용하지 않는다.
- WebSocket 재접속과 HTTP 폴백이 누락 이벤트를 순번대로 복구한다.
- 전투 종료 뒤 공개된 시드와 규칙 버전으로 서버 이벤트를 재현할 수 있다.
- 1,000 CCU/500 전투 부하 시험에서 API·DB·메모리·네트워크 지표를 기록한다.
