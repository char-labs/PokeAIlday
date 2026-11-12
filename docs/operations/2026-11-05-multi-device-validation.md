# 다기기 활동 검증 · 2026-11-05

기준: [승인 스펙](../specs/2026-11-05-multi-device-activity-design.md), [구현 계획](../archive/plans/2026-11-05-multi-device-activity.md).

## 재현

```sh
make check
make macos-test
./services/api/gradlew -p services/api test --tests 'com.pokeaildaytests.integration.gamesync.MultiDeviceActivityIntegrationTest' --console=plain
```

앱 빌드는 `apps/macos`에서 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -workspace PokeAIlday.xcworkspace -scheme PokeAIlday -destination 'platform=macOS' build`로 확인한다. 테스트·빌드만 수행하며 펫 앱은 실행하지 않는다.

## 검사 범위

- 최초 활성화의 멱등성, 과거 활동 미지급, 활성화된 저장본 PUT 및 위조 전환 차단.
- 활동 batch 재시도, 이벤트 ID 재사용 거부, 겹치는 범위·역순 도착·다른 계정 분리.
- 원장·성장·영수증·이벤트의 rollback 및 같은 요청 재시도.
- 계정당 조우 하나, 이전 회차의 지연 활동은 성장 전용, 종료 후 새 회차의 활동으로만 출현.
- 레벨별 성장 비용·남은 토큰·진화 선택 대기 보존.
- 배틀 이어받기 fence, 늦은 이전 기기의 공격 거부, 같은 턴 경합, 명령 영수증 재시도.
- 두 기기의 알림 claim 중 하나만 성공.
- 로컬 큐 재시작·계정 전환·쓰기 실패, 복사 로그·새 세션 첫 완료·파일 교체·대용량 범위 분할.
- 후속 이벤트 실행 대기열을 고의로 채운 상태에서도 핵심 저장은 커밋되고, 실제 stale 판정 API와 복구 서비스로 projection 및 미완료 publication이 수렴하는지 확인.

## 부하 조건과 해석

로컬 PostgreSQL 18 Alpine Testcontainers와 실제 Spring 트랜잭션·jOOQ·JPA 경로를 사용한다.
2/16/32 worker 각각 동일 계정·서로 다른 계정·동일 범위 중복 전송을 실행한다.
각 시나리오의 측정 전 10회 준비 요청을 실행하고, worker당 20회 요청을 측정한다.
측정 요청은 총 3,000건이며 준비 요청 90건은 지표에서 제외한다.

HTTP/TLS·네트워크·실제 두 대 Mac·장시간 운영 부하는 포함하지 않는다. 아래 처리량은 로컬의
짧은 트랜잭션 부하 결과이며 운영 용량이나 SLA를 의미하지 않는다. 지연은 메서드 진입부터
트랜잭션 커밋까지이며, 이벤트 후속 처리·복구 완료 대기는 처리량 측정 구간과 구분한다.

coreErrors는 핵심 트랜잭션 오류 수다. dispatchRejectionLogEntries는 후속 작업 제출 거부의
로그 항목 수이며, 버려진 성장이나 손실된 요청 수가 아니다. 각 시나리오 뒤에 최신 projection과
미완료 publication 0건을 확인한다. 검증은 테스트에서 stale 기준을 단축하고 실제 복구 API를 호출한다.
운영은 기본 PUBLISHED/RESUBMITTED 5분, PROCESSING 10분 stale 기준과 1분 점검·재시도 주기를 유지한다.
화면은 별도의 2초 canonical polling으로 갱신되므로 이 후속 projection 복구를 기다리지 않는다.

## 발견하고 수정한 사항

- Repository의 예외 변환으로 잘못된 활동 ID 재사용이 500으로 빠질 수 있어, 도메인 예외를 HTTP 400으로 명시적으로 변환했다.
- 이벤트 실행 한도 4개에 대기열이 없을 때 과도한 제출 거부가 발생했다. 4개 virtual-thread worker와 유한 256개 대기열로 보완하고 초과 시 영속 복구를 유지했다.
- 새 CLI 세션의 첫 완료가 baseline으로 누락되는 경우, 큰 활동 범위가 서버 상한을 넘는 경우를 회귀 테스트로 고쳤다.
- 결과 미확인 명령이 다른 기기의 새 버전 이후에도 이어받기를 막는 경우, 확정 버전이 기존 expectedVersion보다 커졌을 때만 대기 봉투를 해제한다. 같은 버전에서는 보존하며 명령을 자동 재실행하지 않는다.

## 실행 결과

- `make check`: layout·웹 빌드·OpenAPI 계약·API lint·전체 API 테스트 통과.
- API: 27개 suite, **99개 통과**, 실패·오류·건너뜀 0.
- `make macos-test`: **87개 통과** (Domain 45, TokenUsageTracking 11, Presentation 31).
- 최종 macOS 앱 빌드: 통과. 앱 실행 및 배포는 수행하지 않았다.
- 고의 대기열 초과: 핵심 저장·원장·receipt 커밋, 미완료 publication 1건 보존, 실제 복구 뒤 최신 projection·publication 0건, 중복 재지급 없음.

| Worker | 시나리오  | 요청 | 처리량(req/s) | p95(ms) | 핵심 오류 | 제출 거부 로그 | 복구 확인 횟수 | 지급 크레딧 |
| -----: | --------- | ---: | ------------: | ------: | --------: | -------------: | -------------: | ----------: |
|      2 | 동일 계정 |   40 |         222.5 |    11.7 |         0 |              0 |              1 |          40 |
|      2 | 다른 계정 |   40 |         424.0 |     6.4 |         0 |              0 |              1 |          40 |
|      2 | 중복 범위 |   40 |         220.4 |    12.2 |         0 |              0 |              1 |           1 |
|     16 | 동일 계정 |  320 |         331.2 |    82.5 |         0 |              5 |              6 |         320 |
|     16 | 다른 계정 |  320 |        1222.3 |    25.9 |         0 |             10 |              5 |         320 |
|     16 | 중복 범위 |  320 |         554.7 |    33.6 |         0 |              5 |              6 |           1 |
|     32 | 동일 계정 |  640 |         275.5 |   261.8 |         0 |            332 |             18 |         640 |
|     32 | 다른 계정 |  640 |        1565.0 |    48.2 |         0 |            326 |             20 |         640 |
|     32 | 중복 범위 |  640 |         510.3 |   150.8 |         0 |            330 |             19 |           1 |

모든 시나리오의 최종 projection은 최신 canonical 버전과 일치하며 미완료 publication은 0건이다.
중복 범위 시나리오는 수백 번 요청해도 크레딧 1만 지급됐다. 제출 거부가 있는 시나리오를
무오류 전달로 표현하지 않는다. 실제 서버 배포 시에는 후속 이벤트 backlog와 복구 지연을 관찰해야 한다.

실제 두 대 Mac을 동시에 실행하는 수동 UX·네트워크 단절 검증은 수행하지 않았다.
이 문서의 테스트는 다기기 요청을 로컬 병렬 작업으로 재현한 통합 검증이다.
