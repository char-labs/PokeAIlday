# 전투 네트워킹과 복구

2026-11-09 후속 책임 결정: 서버 판정은 PvP에 적용하고 야생/NPC/관장전은 클라이언트 판정으로 유지한다. 아래 기존 서버 배틀 통신 설명은 보존된 경로이며 전체 싱글플레이를 다시 서버로 이전하는 목표가 아니다. [책임 명세](../specs/2026-11-09-client-server-responsibilities.md) · [새 온라인 설계 초안](../specs/2026-11-09-online-services-design.md).

> 아래는 전투 네트워크의 목표 설계다. 현재 사용자 간 기능은 HTTP 기반 [도전장 송수신](../domain/battle/invitations.md)과 앱 실행 중 polling 알림이며, PvP 전투 실행·WebSocket·APNs를 구현했다고 주장하지 않는다.

## 전송 역할

- **HTTP**: 로그인, 매치메이킹, 전투 행동 명령, 전투 상태·이벤트 복구.
- **Raw WebSocket**: 전투 이벤트가 생성됐다는 저지연 알림.
- **HTTP 폴링**: WebSocket 차단·절전·재배포·재접속 실패의 정식 폴백.

WebSocket은 권위 있는 행동 실행 경로가 아니다. 앱은 알림을 놓쳐도 `GET /battles/{battleId}/events?after={sequence}`로 순서대로 복구한다.

## 연결 정책

- 전투 화면에서만 연결한다. 일반 펫·동기화 사용자는 연결하지 않는다.
- 45초 heartbeat와 지수 백오프 + jitter를 사용한다.
- 재연결 요청에는 마지막 수신 sequence를 포함한다.
- 동일 사용자·기기의 동시 전투 연결 수와 메시지 크기를 제한한다.
- 재연결 실패 시 2~5초 간격 폴링으로 전환하고, 성공하면 폴링을 중지한다.

## 초기 배포와 확장

초기에는 단일 Spring Boot 서비스가 REST와 WebSocket을 모두 제공한다. PostgreSQL outbox와 `LISTEN/NOTIFY`는 커밋된 전투 이벤트를 같은 서비스의 연결에 전달하는 보조 수단이며, 내구성은 언제나 `battle_event` 테이블이 제공한다.

다음 중 하나가 부하 시험 또는 운영에서 확인되면 WebFlux realtime gateway를 별도 서비스로 분리하고 Redis Pub/Sub를 추가한다.

- 1,000 CCU/500 전투 시험에서 p95 목표를 넘김
- 지속 heap 70% 초과 또는 GC 지연
- 재배포 때 허용할 수 없는 전투 연결 손실
- 2,000 초과 동시 전투 연결 또는 다중 리전 요구
