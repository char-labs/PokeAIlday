> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/battle/pvp.md](../../domain/battle/pvp.md), [docs/architecture/server-and-sync.md](../../architecture/server-and-sync.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# PvP 연결 풀 병목 수정과 단계별 용량 검증

Status: Verified (사용자가 선택한 로컬 수정·검증 범위)
Last verified: 2026-11-06

사용자의 “그렇게 진행해줘” 요청으로 기존 PvP 동작을 보존하면서 연결 풀 병목을 수정하고 50/100/150/200/300명 단계별 HTTP 부하를 검증한다. 근거는 [기존 1,000명 시험](../../operations/load-tests/2026-11-06-pvp-1000.md)이다. 개인정보 수집·배틀 규칙·명령 영수증·트랜잭션 원자성은 바꾸지 않는다.

- 재현과 연결 점유 증거를 확보한 뒤 최소 수정한다. 풀 증설로 문제를 숨기지 않는다.
- 회귀 테스트로 연결 반환과 동시 명령 진행을 검증한다. 기존 PvP와 이벤트 전달/롤백 검증을 유지한다.
- 단계별 조회·선택 p95 <= 500ms, p99 <= 1,000ms, 오류율 < 0.1%를 제안된 판정 기준으로 사용한다. 실제 턴 진행·목표 요청량 유지도 확인한다.
- Oracle A1 2 OCPU/12 GiB에서 검증하려면 SSH 접근과 격리 시험 환경이 필요하다. 로컬 결과나 CPU 수 제한을 Oracle 실측으로 표기하지 않는다.
- 장기 지속/실제 공격·아이템·종료/재매칭 미포함 범위는 명시한다. 운영 배포·기존 DB 변경·커밋·푸시는 별도 승인 없이는 하지 않는다.

계획: [구현/검증 체크리스트](../plans/2026-11-06-pvp-load-capacity.md).

## 원인과 최소 수정

누수 감지 로그에서 `PvpBattleService.submit` 트랜잭션 시작 시 빌린 Hibernate 연결을 점유한 HTTP 스레드가, 트랜잭션 이후 `settle -> PvpRepository.find`의 jOOQ 조회용 추가 연결을 기다리는 것을 확인했다. 기본 OSIV가 요청 종료까지 JPA EntityManager와 연결을 유지해 풀 고갈 시 순환 대기가 발생한다.

DTO만 응답하는 서버에서 `spring.jpa.open-in-view=false`로 요청 수명과 JPA 세션 수명을 분리한다. JPA 쓰기·jOOQ 조회의 기존 트랜잭션 경계, 명령 영수증과 이벤트 정책은 유지한다. 풀 크기를 늘리지 않는다.

`JpaConnectionReleaseIntegrationTest`는 HTTP 요청 안에서 JPA 트랜잭션 후 jOOQ 조회를 수행한다. Flyway 시작 후 풀을 1개로 줄인 재현에서 수정 전 HTTP 500/연결 대기 실패, 수정 후 3회 연속 HTTP 200을 확인했다. 사용자는 Oracle 접근 대신 우선 로컬 수정·검증을 선택했다.

## 검증 결과

50/100/150/200/300명 각각 60초 시험에서 p95/p99·오류율·목표 조회 건수·실제 턴 진행 기준을 충족했다. 1,000명 60초 시험은 오류 0건으로 진행했으나 지연 SLO를 초과했다. 이는 성능 측정 결과이며 1,000명 목표를 통과했다고 표시하지 않는다. 전체 API 회귀와 lint도 성공했다. [수치·원시 집계·제한](../../operations/load-tests/2026-11-06-pvp-capacity-after-fix.md)을 따른다. Oracle 실측은 사용자 선택에 따라 이번 범위에서 제외됐으며 미검증이다.

## 승인된 후속 시험: ARM 2 CPU / 12 GiB 모의 환경

사용자가 실제 Oracle VM이 없음을 확인한 뒤 로컬 자원 제한 모의 시험을 승인했다.
API와 PostgreSQL을 ARM64 Linux 컨테이너로 실행하고 동일 cpuset `0,1`에 배치해 합산 실행 코어를 두 개로 제한한다. 메모리는 API 8 GiB, DB 4 GiB로 제한하고 swap은 금지한다. 요청 발생기는 Mac 호스트의 별도 프로세스이다. JVM의 processor count만 변경한 모의를 사용하지 않는다.

합성 계정/배틀 fixture 준비는 측정 전에 종료하며, 측정 중에는 제한 밖 Spring 서버/DB 작업자가 동작하지 않는다. 단계마다 격리 DB를 새로 만들고 측정 후 해당 컨테이너·익명 볼륨·네트워크만 정리한다. 50/100/150/200/300명 각각 60초, 기존 HTTP 지연·오류·턴 진행 기준을 유지한다. Docker inspect와 실제 cgroup 파일로 제한을 확인하고 CPU 사용량/메모리 peak를 기록한다. 이 시험은 Ampere 성능이나 OCI 디스크/네트워크를 재현하지 않으며 Oracle 실측으로 표시하지 않는다.

후속 시험 완료: [자원 제한 결과](../../operations/load-tests/2026-11-06-arm-2cpu-12g.md). 50/100명은 최초 시험을 통과했고 150/200/300명은 지연 기준을 초과했다. 100/150명 120초 재시험은 전체 및 두 60초 구간에서 통과했다. 150명에서 실행 편차가 있으므로 최대 동접으로 확정하지 않는다. 재현 도구와 k6 실행법은 [부하 시험 안내](../../../scripts/load/README.md), 후속 제안은 [개선 spec 초안](../../specs/2026-11-06-pvp-performance-improvements.md)을 따른다.
