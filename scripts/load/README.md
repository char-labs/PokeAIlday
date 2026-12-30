# 격리된 PvP 부하 시험

기존 결과는 Node.js 사용자 정의 드라이버로 측정했다. k6 드라이버는 같은 요청 간격과 행동 규칙을 별도로 구현하며, 이전 결과를 k6 측정값으로 바꾸어 해석하지 않는다.

## 실행

저장소 루트에서 실행한다. Python 3, Java 25, Node.js, Docker ARM64 환경이 필요하고, k6 드라이버는 k6가 추가로 필요하다(로컬 설치 버전 2.2.0).

```sh
# 기존 Node 드라이버
make api-load-constrained

# k6 드라이버
make api-load-k6

# 짧은 연결·계약 확인. 용량 판정용 시험이 아님
PVP_LOAD_STAGES=2 PVP_LOAD_SECONDS=4 make api-load-k6

# 100명, 50개 배틀, 60초
PVP_LOAD_STAGES=100 PVP_LOAD_SECONDS=60 make api-load-k6
```

기본 단계는 50, 100, 150, 200, 300명이다. `PVP_LOAD_STAGES`는 쉼표로 구분한 짝수 인원, `PVP_LOAD_SECONDS`는 2~240 사이의 짝수 초를 받는다. `PVP_LOAD_OUTPUT_DIR`로 새 결과 디렉터리를 지정할 수 있다. 두 드라이버를 동시에 실행하면 공유 호스트 자원 경합 때문에 결과 해석이 어려워진다.

## 파일 구성과 측정 범위

- `run-constrained.py`: 빌드, 단계별 전용 PostgreSQL/API 컨테이너, 테스트 fixture 준비, cgroup 검증, 결과·DB 진행 검증과 정리를 담당한다.
- `pvp-client.mjs`: Node.js HTTP 드라이버. nearest-rank 백분위와 60초 구간 집계를 제공한다.
- `pvp-k6.js`: 외부 모듈 없이 실행하는 k6 드라이버. VU마다 한 플레이어를 유지하며 k6 Trend 백분위를 집계한다. 분단위 집계는 제공하지 않는다.

두 드라이버 모두 최대 20명에게 순차 GET warmup을 수행한 다음 측정을 시작한다. 각 플레이어는 최초 요청을 2초 범위에 분산하고, 2초마다 배틀을 조회한다. 새 턴이며 이전 행동 응답 이후 최소 6초가 지나면 MOVE를 제출한다. 요청 제한 시간은 30초다. 응답의 배틀 ID, ACTIVE 상태와 정수 턴을 확인한다. fixture는 KO가 나지 않는 시험용 기술을 사용하므로 이 결과는 실제 공격·교체·종료가 섞인 서비스 전체 부하를 대표하지 않는다.

측정용 지연은 요청 시작부터 응답 본문 수신까지의 시간이다. k6 기본 `http_req_duration`과 구별해 `pvp_poll_ms`/`pvp_action_ms`로 기록한다. 공통 `http.json`에서는 warmup을 제외한다. k6 원본 summary의 기본 HTTP 지표에는 warmup이 포함된다. Node의 nearest-rank와 k6의 기본 Trend 백분위 계산, 연결 풀 방식이 다르므로 두 드라이버의 값이 완전히 같을 것으로 기대하면 안 된다.

## 자원 조건과 판정

API와 DB는 동일한 CPU 0,1을 공유한다. 메모리는 API 8 GiB, DB 4 GiB로 제한하고 swap을 끈다. API JVM 최대 heap은 4 GiB다. 컨테이너의 실제 CPU·메모리·swap 제한과 JVM의 유효 CPU 수를 검증한다. 부하 생성기는 컨테이너 제한 바깥의 같은 로컬 호스트에서 실행한다.

이는 로컬 ARM의 2 CPU/12 GiB 제한 시험이며 Oracle Ampere 2 OCPU의 실측이 아니다. CPU 세대, 저장 장치, 네트워크 및 호스트 경합 차이가 있으므로 Oracle 최대 동접 수 확정에는 해당 VM과 별도 부하 발생기가 필요하다.

각 요청 종류의 p95 ≤ 500 ms, p99 ≤ 1,000 ms, HTTP 오류율 < 0.1%, 예정 조회 횟수 충족을 검사한다. 별도로 잘못된 상태/JSON 등 실패가 없어야 하고, DB의 모든 배틀이 ACTIVE 상태로 실제 턴 진행을 보여야 한다. 드라이버 프로세스가 실패하거나 완료하지 못한 단계는 통과로 처리하지 않는다. k6는 threshold 위반 시 비영 종료하더라도 생성한 결과를 보존한다.

## 결과와 정리

기본 출력은 Git에서 제외된 `docs/generated/pvp-constrained/<실행 ID>/` 아래에 저장한다.

- `summary.json`: 단계별 종합 결과
- 단계별 `http.json`: 드라이버 공통 집계, 상태 코드, 실패 수와 스케줄 지연
- k6의 `http.json.k6-summary.json`: k6 원본 집계
- 단계별 `result.json`: 자원 조건과 DB 진행을 포함한 판정
- 빌드·fixture·API·드라이버 로그

runner는 자신이 만든 컨테이너·네트워크·볼륨만 정리한다. 세션 토큰이 포함된 private fixture는 단계 종료 시 삭제하며 커밋하지 않는다. 강제 종료 때문에 남은 자원은 실행 로그의 해당 실행 ID로 확인하고 정리한다. 운영 DB나 외부 서비스에는 이 fixture와 스크립트를 사용하지 않는다.

k6를 직접 호출해야 할 때는 runner가 준비한 전용 fixture에 대해 아래 환경변수를 전달한다. HTTP loopback 명시 포트만 허용하고 redirect를 따라가지 않는다.

```sh
PVP_LOAD_BASE_URL=http://127.0.0.1:12345 \
PVP_LOAD_FIXTURE=/absolute/private/players.json \
PVP_LOAD_SECONDS=60 \
PVP_LOAD_RESULT=/absolute/output/http.json \
k6 run --no-usage-report scripts/load/pvp-k6.js
```

fixture 형식은 `[{"battle":"배틀 UUID","token":"시험용 세션 토큰"}, ...]`이며 원소 하나가 VU 하나다. `k6 inspect`로 정적 검사할 때는 `--include-system-env-vars`도 전달한다. 토큰과 fixture 내용을 로그로 출력하지 않는다.

### 저비용 서버 비교

```sh
PVP_LOAD_SMALL=1 PVP_LOAD_CURSOR=1 PVP_LOAD_STAGES=50,100,150 PVP_LOAD_SECONDS=60 make api-load-k6
```

`PVP_LOAD_SMALL=1`은 Corretto 25 Alpine ARM64, API 1 GiB, PostgreSQL 512 MiB, JVM 128~512 MiB로 제한한다. CPU 두 개를 공유한다. 설정하지 않으면 기존 12 GiB 프로필이다.
`PVP_LOAD_CURSOR=1`은 k6의 각 사용자가 직전 GET 응답의 eventCursor를 다음 GET의 after로 넘기고 이벤트 개수와 위치가 일치하는지 검사한다. POST는 기존처럼 전체 응답을 받는다. 조회 주기와 행동 주기는 바뀌지 않는다.
기존 조회 방식을 비교하려면 PVP_LOAD_CURSOR를 생략한다. summary.json의 received_bytes는 예열 20건을 포함한 k6 수신량이다.
