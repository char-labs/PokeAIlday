# 서버·온라인 서비스·세이브 동기화

## 승인된 목표 경계 (2026-11-09)

싱글플레이 성장·조우·전투·포획·관장전은 macOS에서 판정한다. 서버는 계정/기기 세션·로그아웃·회원탈퇴, PvP 판정, 교환 소유권, 클라우드 세이브·동기화를 맡는다. 로컬 포켓몬을 캐주얼 PvP·교환에 그대로 사용하되 오프라인 성장의 진위를 인증한다고 주장하지 않는다.

[책임 명세](../specs/2026-11-09-client-server-responsibilities.md)와 [ADR-0002](../adr/0002-local-game-and-online-services.md)가 과거 서버 소유 싱글플레이 목표를 부분 대체한다. [11월 설계 초안](../specs/2026-11-09-online-services-design.md)의 두 대안 중 2026-12-23에 양쪽 백업 후 하나 선택(A)을 채택했다. 동시 진행 합산(B)은 적용하지 않는다.

## 선택형 온라인 서비스 (2026-12-23, 개발 중)

[현재 명세](../specs/2026-12-23-offline-first-services.md)와 [OpenAPI](../../packages/api-contracts/openapi.yaml)를 따른다. 기본 macOS 빌드는 게임 서버 없이 실행한다. [로컬 ARM 환경](../../infra/arm/README.md)은 장애·복구 검증용이며 운영 배포와 고가용성은 보장하지 않는다.

### API 접속 경계

Mac의 운영 주소는 웹 호스팅과 독립된 HTTPS 출처다. [운영용 ARM 구성](../../infra/arm/HOST.md)은 Nginx에서 TLS를 종료하고 허용한 Mac API만 내부로 전달한다. 인터넷으로 포트를 열지 않는다. 기존 Vercel 정적 웹에 API 프록시를 두지 않으며 이 구성에서는 대시보드용 웹 세션을 끈다. 앱에서 연 로그인 선택 페이지는 API의 인증 시작 주소로 브라우저를 이동할 수 있다. 사설망 연결을 제공하기 전에는 다른 기기의 온라인 기능을 활성화할 수 없다. 로컬 개발에서는 API를 루프백에 직접 연결한다.

### 장애와 동의

- 게임 서버가 중단돼도 성장·조우·NPC전·로컬 저장/복원·근처 대전과 교환을 계속한다. GitHub 프로필 펫은 GitHub에 직접 게시하므로 GitHub 자체의 연결과 권한이 필요하다.
- Google 또는 GitHub로 처음 로그인하면 계정과 기기 세션을 만든다. 세이브 업로드에는 별도 동의가 필요하다. 게임 서버는 README 저장소 쓰기 권한을 받지 않는다.
- 동기화 실패 시 로컬 기록을 보존하고 나중에 재시도한다. 로그인·회원탈퇴·전적 조회·온라인 대전·교환은 서버 응답이 필요하다. 결과를 모르면 기존 요청이나 거래의 서버 상태부터 확인한다.

### 클라우드 저장과 복구

1. `GET /v1/cloud/save`는 현재 계정의 최신 저장본을 반환한다. `?version=N`으로 보관 중인 버전을 조회한다. 저장본이 없으면 404다. 기존 `/v1/game-save`는 별도 형식이며 자동 이관하지 않는다.
2. `PUT /v1/cloud/save`는 `expectedVersion`(첫 저장 0), `schemaVersion`(1), `state`(최대 2 MiB)를 받는다. [게임 필드와 검증 경계](typed-game-state.md)에 따라 진행 데이터만 받는다. CLI 원본·대화·토큰 카운터·분석 기록·근처 대전 전적·기기 자격 증명은 저장 대상에서 제외한다.
3. 계정 행을 잠근 뒤 현재 버전을 비교한다. 같은 내용의 직전 쓰기를 재시도하면 기존 결과를 반환한다. 다른 변경이 먼저 반영되면 409로 알린다. 클라이언트는 서버와 로컬 저장을 백업하고 선택을 받은 뒤 양쪽이 그대로인지 재확인한다. 선택 전후의 서버 소유권 검증을 생략할 수 없다.
4. `cloud_save_versions`에는 계정별 최근 5개 버전을 보관한다. 기기별 충돌 백업과 서버 재해 복구용 백업은 별도다. 동기화를 끄면 추가 동기화를 중단하고 서버 저장본은 남긴다.

### 대전·교환·전적

- 클라우드 대전은 경기 생성 시 전용 규칙 버전 `cloud-pvp-v1`을 고정한다. 서버는 현재 종과 이전 진화 단계의 레벨별 기술 및 사용 가능한 기술머신을 확인한다. 미지원 기술은 경기 복사본에서만 PP를 0으로 두고 선택을 막는다. 모든 기술이 미지원이거나 특성을 판정하지 못하면 참가를 거절한다. 버전별 데이터는 기존 경기가 끝날 때까지 보존한다.

- 클라우드 참가자는 최근 저장본에서 복사한 대표로 대전한다. 서버는 카탈로그 기준으로 참가 자격과 능력치를 검증한다. 레거시 참가자와 혼합하지 않으며 도구 사용과 모험의 HP·PP·상태 변경을 막는다. `GET /v1/cloud/history`에서 서버가 확정한 대전 승·패·무와 로컬 저장본 기준 리그 승수·재대결에서 이긴 상대 수를 구분한다.
- `/v1/cloud/trades`는 시험 기능이다. `pokeailday.cloud.trade-enabled`는 기본적으로 꺼져 있다. 활성화 전에 지닌 도구와 모든 교환 진화 동작을 검증해야 한다. 제안·수락 때 각각 개체와 저장 버전을 고정하고 제안자가 최종 확인하면 양쪽 소유권과 저장을 한 트랜잭션에 반영한다. 미확정 거래는 같은 ID로 조회한다. 버전 변경·만료·취소 시 새로 제안한다. 소유권을 넘긴 개체 ID는 이전 저장을 올려 되살릴 수 없다.

### 웹 대시보드

정적 웹의 README 편집기는 템플릿과 정렬을 선택해 미리보기와 복사용 코드를 제공한다. 사용자 저장소에 직접 쓰지 않는다. 웹의 `NEXT_PUBLIC_CLOUD_ENABLED=1`과 API의 `GITHUB_WEB_LOGIN_ENABLED=true`(Compose의 `ARM_WEB_LOGIN`)를 모두 설정하고 같은 출처의 HTTPS에서 `/v1`을 제공해야 웹 로그인을 쓸 수 있다. 기본은 꺼짐이다.

웹 로그인은 `web` 또는 `web-en` 콜백을 사용한다. 브라우저는 일회용 코드를 URL 조각에서 즉시 제거하고 시작 탭에서 만든 기기 ID와 함께 교환한다. 1시간 동안 유효한 웹 세션은 메모리에만 두고 계정 확인·전적 읽기·`/v1/cloud/dashboard` 설정 조회와 저장·로그아웃만 허용한다. 저장하는 설정은 템플릿과 정렬뿐이다. 세이브 읽기·쓰기, 회원탈퇴, 교환, 세션 연장은 허용하지 않는다.

## v0.1.0 실행 경계 (2026-11-06 기록)

당시 macOS 기본 빌드는 로컬 싱글플레이만 제공했다. 로컬 저장을 기존 서버 저장으로 자동 복사하지 않는다. [macOS 런타임](macos-runtime.md)과 [당시 명세](../archive/specs/2026-11-06-local-single-player-v010.md)를 참고한다.

## 보존된 서버 구현의 책임 (이행 전)

Spring Boot 서버는 GitHub 인증, 기기 세션, 활동 크레딧 중복 제거, 게임 상태 동기화와 전투 결과를 담당한다. 다기기 활성화 이후 성장·조우는 서버가 계산한다. 다만 로컬 CLI 활동은 클라이언트가 보고하는 것으로 서버가 실제 토큰 사용의 진위를 증명하지는 않는다.

## 영속성 및 삭제

JPA aggregate는 공통 `BaseEntity`에서 생성·수정 시각과 `deleted_at` timestamp soft delete를 상속한다. ID와 `@Version`은 엔터티별로 선언한다. 엔터티 간 관계는 객체 참조 대신 ID 컬럼으로 저장하고, 조회는 `DSLContext`로 필요한 열만 join/projection한다. 데이터베이스 FK와 cascade는 사용하지 않으므로 use case가 참조의 존재·소유권을 검증하고 삭제 시 관련 데이터 생명주기를 명시적으로 처리한다. jOOQ 조회는 soft-deleted aggregate를 직접 제외한다.

JPA Open Session in View는 비활성화한다. HTTP 응답은 DTO로 구성하며, 트랜잭션이 끝난 Hibernate 연결을 요청 종료까지 보유한 채 후속 jOOQ 조회용 연결을 기다리지 않게 한다. 관련 회귀와 부하 근거는 [PvP 용량 검증](../archive/specs/2026-11-06-pvp-load-capacity.md)을 따른다.

## 기존 서버 판정 경로의 동기화 원칙

### 다기기 활동 동기화 (2026-11-05)

기존 저장본 선택은 최초 연결의 기준점 설정으로 남는다. `/v1/game/activity/activate` 이후
전체 세이브 PUT으로 성장·게임 상태를 덮어쓰지 않고 활동 범위와 명령을 전송한다.
각 Mac은 비식별 원본 키와 로컬에서 환산한 크레딧 범위를 계정별 영속 큐에 보관한다.
원본 CLI 로그·프롬프트·응답·경로·원시 토큰 카운터는 업로드하지 않는다.

`game_activity_ranges` 하나를 추가해 원본별 겹치는 범위의 합집합을 계산한다.
계정별 트랜잭션 잠금 아래 원장·성장·조우·기존 명령 영수증을 함께 확정한다.
영수증 재시도는 같은 응답을 반환하며, 계정 삭제 시 원장도 기존 삭제 트랜잭션에서 제거한다.
기존 `processedTokens`는 활성화 후 공유 활동 기준점으로 사용하지 않는다.

계정의 조우 충전 회차는 완료 시 폐쇄된다. 닫힌 회차나 회차 미확인 상태의 늦은 활동은
성장에만 반영한다. 조우는 계정당 하나이며 현재 v6 출현 조건은 CLI 새 활동 25 credit 또는 Desktop 인정 활동 180초 상당의 혼합 진행률이다.
조우 종료 후 최소 180초 간격을 적용하며 무료 회복 쿨다운 1200초와 분리한다. 기존 불변 카탈로그와 진행 중 조우는 보존한다.

배틀 조작 기기와 증가하는 권한 세대 번호를 세이브 JSON에 보관한다. 다른 Mac에서 이어받으면
이전 기기의 늦은 공격을 거부한다. 최신 상태 전달은 기존 2초 루프의 polling이며 WebSocket은 구현 범위가 아니다.
충돌한 행동은 최신 상태를 반영하고 사용자의 재입력을 받는다. 공격·포획을 자동 재실행하지 않는다.
상세 수락 기준: [다기기 스펙](../specs/2026-11-05-multi-device-activity-design.md).

### 레거시 세이브와 공통 원칙

1. Google 또는 GitHub로 계정을 연결하고 기기별 세션을 발급한다. GitHub access token은 보관하지 않는다.
2. macOS 앱은 게임 데이터를 로컬에 먼저 저장한 뒤, 저장 문서 전체를 `expectedVersion`과 함께 전송한다.
3. 서버는 인증 세션의 사용자 ID를 기준으로 버전을 검사하고 DB 트랜잭션에서 저장한다.
4. 버전이 다르면 `409 STALE_STATE_VERSION`과 서버 스냅샷을 반환한다. 클라이언트는 로컬/서버본을 보존해 사용자가 선택하게 한다.
5. 재시도 중에도 로컬 데이터는 지우지 않는다. AI 원본 로그와 토큰별 카운터는 서버로 전송하지 않는다.
6. 서버본과 로컬본이 모두 있으면 최초 로그인에서도 사용자 선택을 받는다. 변경되지 않은 세이브는
   지문으로 판별해 업로드하지 않으며, 실패한 변경은 앱 활성 중 30초 간격으로 재시도한다.
7. 세션은 30일 만료이며 만료 7일 전부터 API 요청 시 회전한다. 이미 만료된 세션은 연결된 제공자로 다시 로그인한다.
8. 게임 정책은 서버가 버전과 함께 제공하고 쓰기 경계에서 다시 검사한다. 클라이언트는 정책을 표시할 수 있지만 최종 규칙 판정을 하지 않는다.
9. 야생 조우·볼 구매·포획은 `/v1/game/commands`를 사용한다. 서버 명령이 적용된 이후의
   잔액·아이템·조우·전투·파티 구성·HP·개체값은 전체 세이브 PUT으로 덮어쓸 수 없다.
   명령 UUID와 응답을 DB에 저장해 네트워크 재시도 시 같은 결과를 돌려준다.
   포켓몬 데이터와 상품 정책의 버전 게시 방법은 `docs/domain/pokemon-catalog.md`를 따른다.
10. 전투 명령은 선택적으로 `presentation` 연출 이벤트를 응답에 포함한다. 명령 receipt에만 보관하며
    게임 저장 상태에는 넣지 않는다. macOS는 서버 저장본을 먼저 반영한 뒤 이전 스냅샷으로 연출하고,
    명령 UUID 중복 제거와 화면 이탈 시 취소를 적용한다. 자세한 범위는
    [배틀 애니메이션](../specs/2026-11-04-hgss-battle-animation.md)을 따른다.

## 필수 데이터

### 기존 서버 판정 저장본의 실전 PvP

초대 수락 시 양측 대표 포켓몬과 규칙 버전을 고정하고 `pvp_matches`에 저장한다.
인증 기기 세션이 회전하거나 앱이 종료돼도 전투는 유지된다. `/v1/pvp/current`로 최신 상태,
`/v1/pvp/{id}?after=N`으로 저장된 이벤트를 조회한다. 앱은 활성 전투에서 약 2초 HTTP polling을 사용하며
WebSocket·APNs 전달 보장은 추가하지 않는다. 상대 선택은 확정 전 공개하지 않는다.
판정은 서버가 배틀별 보안 시드와 턴에서 재현 가능한 난수로 수행한다.

선택 접수는 먼저 커밋하고, 판정 트랜잭션에서 양측 저장·전투·소비 원장·명령 기록을 함께
갱신한다. 양측 사용자 ID 순서로 기존 게임 저장 잠금 후 전투 행을 잠근다. 활성 PvP 중
일반 게임 명령·PUT·활동 업로드는 `409 PVP_ACTIVE`로 거절한다. 앱의 활동 outbox는 승인 전
삭제되지 않으므로 종료 후 재전송한다. 신규 전투·보상과 별개로 성장 입력을 잃지 않는다.
일시 DB 장애 후 영속 선택을 재처리하고, 판정 저장 실패가 확인되면 무효화와 멱등 보상을
진행한다. [복구 절차](../operations/pvp-recovery.md)와 [전투 정책](../domain/battle/pvp.md)을 따른다.

- `pvp_matches`: 참가자, 시드, 규칙 버전, 명령, 전투 상태, 소비 원장과 보상 완료 상태.
- `pvp_failures`: 전투·턴·오류 종류와 발생 시각. 인증 정보나 원본 로그를 보관하지 않는다.

### 기존 게임·인증 데이터

- `app_users`: 제품 사용자 ID와 연결된 Google sub 또는 GitHub 숫자 ID·로그인명. 제공자별로 한 계정만 연결한다.
- `device_sessions`: 해시된 기기 세션 토큰, 기기 식별자, 폐기/만료 시각.
- `game_saves`: 계정별 JSON 스냅샷, 스키마 버전, optimistic lock 버전.
- `oauth_states`, `login_codes`: 짧은 만료 시간을 갖는 일회성 OAuth state와 앱 교환 코드.
- `usage_events`: 멱등 키, 정규화된 사용량, XP 결과, 발생 시각.
- `daily_xp_totals`: 30일 뒤 압축한 일별 집계.
- `game_states`: 사용자별 현재 게임 스냅샷과 `state_version`.

## 기존 게임 API 오류 계약

| 응답                      | 의미                       | 클라이언트 처리                                       |
| ------------------------- | -------------------------- | ----------------------------------------------------- |
| `200`                     | 세이브 저장 또는 조회 성공 | 응답 스냅샷과 version 적용                            |
| `409 STALE_STATE_VERSION` | 오래된 세이브 버전         | 양쪽 저장본 보존 후 사용자 선택                       |
| `422`                     | 서버 게임 정책 위반        | 현재 정책을 다시 조회하고 로컬 상태를 사용자에게 설명 |
| `401/403`                 | 세션 만료/폐기             | 재인증, 기존 로컬 게임 보존                           |
| `429`                     | 동기화 빈도 초과           | `Retry-After` 뒤 재시도                               |
| `5xx`/네트워크 오류       | 서버 일시 장애             | 지수 백오프 후 재시도, 로컬 큐 유지                   |

사용량 원본 이벤트는 30일 후 일별 집계로 압축한다. 압축은 재실행해도 같은 결과가 나오도록 날짜·사용자 범위 단위의 멱등 작업으로 만든다.

## 로그아웃과 회원탈퇴

로그아웃은 현재 기기 세션을 폐기하고 로컬 펫은 유지한다. 새 클라우드 경로에서 서버에 연결되지 않으면 이 Mac의 인증만 지우고 서버 세션 폐기를 확인할 수 없다고 알린다. 회원탈퇴는
`DELETE /v1/auth/account`로 서버 계정·세션·로그인 코드·세이브·명령 영수증·전투 기록을
하나의 트랜잭션에서 삭제한다. 클라우드 버전과 대시보드 설정도 삭제한다. identity의 동기 `AccountDeleting` 이벤트를 각 모듈이 처리한다.
토큰 갱신·기기 폐기·회원탈퇴는 세션 행보다 계정 행을 먼저 잠근다. 기기 폐기가 갱신을 기다린 경우 새로 발급된 세션도 폐기한다. 탈퇴가 먼저 커밋되면 갱신은 401을 반환하고, 갱신이 먼저 커밋되면 탈퇴가 후속 세션까지 삭제한다.
탈퇴에 성공하면 이 Mac의 인증과 동기화 상태만 지우고 로컬 모험과 백업은 유지한다(2026-12-28 사용자 결정, [탈퇴 정책](../specs/2026-11-05-account-lifecycle.md)). 탈퇴에 실패해도 로컬 모험은 그대로다. 비활성 상태인 이전 온라인 경로(`OnlineGameSession`)에는 탈퇴 후 로컬 게임을 초기화하는 코드와 안내 문구가 남아 있다. 이 경로를 다시 켜려면 먼저 이 정책에 맞춘다. 다른 기기의 로컬 파일, 원본 CLI 로그, GitHub 계정과 README는 삭제 대상에서 제외한다. 백업 보관본의 즉시 삭제는 보장하지 않는다.

초기 세이브 PUT과 지연 실시간 버전 이벤트도 같은 계정 행을 먼저 잠근다.
탈퇴가 먼저 커밋된 계정의 PUT은 401로 종료되고, 지연 이벤트는 버전 프로젝션을 만들지 않고 완료된다.

### 앱에서 시작한 Google·GitHub 로그인

1. Mac은 기기 ID, 임의의 상태값과 S256 챌린지를 `POST /v1/auth/attempts`로 보낸다. 5분 유효한 일회용 시도 ID만 `https://pokeailday.com/login/#attempt=…` 또는 `/en/login/`의 URL 조각으로 전달한다. 검증용 원문은 Mac 메모리에 남는다.
2. 웹이 조각을 지우고 사용자가 제공자를 선택하면 빌드에 지정된 HTTPS API의 `/v1/auth/{provider}/start`로 이동한다. 앱 연결 요청은 `provider` 조각으로 표시할 버튼을 한정하고 서버가 실제 요청과 대조한다. 사용자가 입력한 임의의 서버 주소로 이동하지 않는다.
3. 서버는 제공자별 10분짜리 상태를 한 번만 소비한다. GitHub 사용자 ID 또는 Google의 서명·발급자·대상·만료·nonce를 검증한 ID 토큰의 sub로 식별한다. 이메일을 요청하거나 자동 병합에 사용하지 않는다. 제공자 토큰은 보관하지 않는다.
4. 브라우저는 `pokeailday://auth/callback`으로 복귀한다. 앱은 상태를 확인한 뒤 2분짜리 코드와 기기 ID, 검증용 원문을 `POST /v1/auth/session/exchange`로 보낸다. 새 앱 코드는 잘못된 증명에도 재사용할 수 없다. 성공한 세션은 Keychain에 저장한다.
5. 기존 사용자에게 다른 제공자를 연결하려면 시작 시 해당 Mac의 유효한 세션과 `linkProvider`를 보낸다. 교환 시에도 세션과 소유자를 재확인하고 같은 사용자 ID로 세션을 교체한다. 다른 사용자에게 연결된 식별자나 기존 제공자 교체는 409로 거절한다. 이미 별도로 생성한 계정끼리 저장을 합치지 않는다.
6. 기존 GitHub 사용자의 UUID와 저장 관계를 V23에서 유지한다. Google 단독 계정에는 GitHub 로그인명이 없다. `GET /v1/cloud/account`는 연결된 `providers`를 반환한다. 로그인 방법과 GitHub 프로필 펫 쓰기 권한은 별도다.

기존 GitHub 세션과 제한된 대시보드 경로는 유지한다. Nginx는 앱 시도 ID가 없는 제공자 시작 경로를 전달하지 않는다. 유효한 인증 상태와 티켓은 합산 10,000개까지 허용하고 만료 자료는 시작 시점 및 60초 주기로 정리한다.

API는 `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET`, `GITHUB_CALLBACK_URL`과 같은 형식의 `GOOGLE_*` 설정을 쓴다. HTTPS 콜백은 각각 `/v1/auth/github/callback`, `/v1/auth/google/callback`이다. 앱과 웹에는 비밀값을 넣지 않는다. [운영 설정](../../infra/arm/HOST.md)을 참고한다.

## Virtual threads and save locking

JVM 25 enables `spring.threads.virtual.enabled=true`. The module-event executor uses four virtual-thread workers, a bounded 256-task queue, rejection when the queue is full, and a 30-second shutdown wait. Persistent event recovery remains responsible for retries after rejected delivery.

Save writes and commands acquire a shared local `ReentrantLock` through `GameSaveRepository.lock`. A fixed set of 256 stripes bounds memory usage; hash collisions may serialize unrelated accounts. Acquisition is interruptible. Locks remain held until synchronous Spring transaction completion, including rollback, rather than being released at method return.

Local locks coordinate one JVM. PostgreSQL transaction advisory locks and row locks remain for first-write and cross-instance correctness, alongside version checks and command receipts. Acquisition currently happens after transaction start, so waiting requests can occupy database connections. Virtual threads do not increase database or connection-pool capacity.

Historical verification: 19 focused tests passed without failures or skips (virtual-thread execution and saturation, commit/rollback lock release, initial/update save races, duplicate commands, persistence rollback, event recovery and architecture). Kotlin lint and `git diff --check` passed. Module verification now checks both production and module-scoped test sources without name-based exclusions. Cross-module integration fixtures live outside the application base package under `com.pokeaildaytests`; they do not expand production module APIs. See [boundary consistency](../archive/specs/2026-11-04-modulith-boundary-consistency.md). No claim of a global pinning audit or load-test capacity is made by these checks.

## Typed save processing

The versioned JSONB save is now exposed and processed as explicit Kotlin snapshot types; dynamic JSON trees are confined to serialization adapters and wire-format tests. See [typed game state](typed-game-state.md) for inventory compatibility, unknown-field preservation, validation and receipt semantics. This does not replace the existing XP trust policy or normalize the database.

## App distribution

The CLOSED `distribution` module owns OS/build release metadata and minimum-supported-build policy. Its named `api` contract exposes the typed update query. Game mutation gating defaults to disabled; authentication, reads and update checks remain accessible. See [app update operations](../operations/app-updates.md) and the [approved design](../specs/2026-11-05-app-update-design.md).

날씨는 기존 공유 전장 스냅샷 `battle.weather(kind, remainingTurns)`에 보관한다. 실제 턴과 같은 트랜잭션에서만 기간·HP·명령 receipt를 갱신하며 재전송은 같은 결과를 반환한다. 연출은 명령 전 `initialWeather`부터 서버의 날씨 이벤트를 재생한다. 조회·폴링은 피해를 재실행하지 않는다. [날씨 규칙](../archive/specs/2026-11-05-hgss-weather.md).

## Game notifications and battle invitations

macOS `GameNotifications` observes committed shared game states, not optimistic activity previews, and owns OS delivery plus account-scoped local deduplication. Wild appearance notifications retain the server claim command and hide encounter identity. The `matchmaking` module persists five-minute invitations, uses the identity module's account-directory contract for trusted names/account locks and participates synchronously in account deletion. Invites use the existing authenticated HTTP stack and bounded polling; accepting does not implement PvP battle execution. See [invitation policy](../domain/battle/invitations.md) and [notification operation boundaries](../operations/game-notifications.md).

## Opponent move policy

New server battles pin `expected-damage-v1`; older battles with no policy retain legacy random selection. The pure `battle :: api` move selector scores owned supported PP-available moves with the shared damage, hit-count and accuracy rules. Selection does not mutate battle state and command receipts bypass reselection. Optional `SaveBattle.opponentPolicy` is retained by the macOS model; existing server-owned battle validation rejects client policy changes or omission. Wild battles and the implemented sequential gym challenges share this execution path. See [opponent selection policy](../domain/battle/opponent-move-selection.md).

## 서버 소유 특성

[HGSS 특성](../domain/battle/abilities.md)은 세이브의 typed `SaveAbility`로 영속화된다. 기존 개체 배정·진화 슬롯 대응·포획 보존은 기존 명령/활동/세이브 트랜잭션과 소유자 잠금 안에서 수행한다. 신규 v3 전투와 PvP만 공통 특성 엔진을 활성화하며 과거 전투 스냅샷과 영수증은 유지한다.

## 기존 GameSyncClient의 첫 실행과 저장 복원 확인

macOS의 첫 포켓몬 진입은 새 모험과 기존 모험 불러오기를 분리한다. `GameSyncClient.inspectExistingSave`는 기존 인증 또는 로그인 후 GET으로 저장 존재 여부를 확인하고 서버 저장이 있으면 기존 충돌 선택 절차를 사용한다. 확인 전·확인 실패 상태는 로컬 `pokeailday.restore-review-required`에 보존하며 서버 쓰기와 활동 활성화를 막는다. 성공한 확인 또는 명시적 로그아웃/탈퇴 시 해당 게이트를 해제한다. 미로그인 새 로컬 모험은 가능하지만 다음 로그인에서 서버 확인을 다시 거쳐야 한다.

빈 파티의 로컬 토큰 기준점은 로컬에 저장할 수 있으나 서버로 업로드하지 않는다. 확인 중 생성 차단, 초기화된 빈 저장으로 기존 저장을 덮어쓰는 UI 차단, 기존 서버 권한/충돌 선택 규칙을 함께 적용한다. 연결 상태는 `GameConnectionPhase`로 표시하고 현재 패널의 다시 확인은 저장·연결 확인에 한정한다. 알 수 없는 결과의 게임 명령을 새 ID로 재발행하지 않는다.

획득 안내 대상 개체 UUID는 로컬 `first-pokemon-guide-id`로 보관한다. 완료/나중에 선택 또는 해당 개체가 없는 저장본으로 복원되면 폐기한다. 이는 클라이언트 안내 상태이며 게임 JSON/API에는 추가하지 않는다. [온보딩 스펙](../archive/specs/2026-11-06-first-pokemon-onboarding.md).

## Desktop 동행 활동 (이전 클라이언트 호환)

현재 macOS 앱은 전면 상태를 수집하거나 heartbeat를 보내지 않는다. 아래 서버 계약은 유지한다. [작업 반응 정책](../archive/specs/2026-11-11-confirmed-agent-activity.md).

`POST /v1/game/activity/desktop`은 인증된 기기에서 provider·활동 초·eventId와 선택적 조우 epochId를 받는다. 대화나 입력 내용은 받지 않는다. `desktop_activity`의 계정별 UTC 일일 합계·부분 시간·연속 기기/시각·최근 CLI 시각을 기존 세이브 잠금 안에서 jOOQ로 갱신한다. XP가 발생하면 기존 성장 서비스/JPA 세이브 및 명령 영수증과 같은 트랜잭션에 저장한다. 최초/오프라인/절전 간격을 보상하지 않는다. 이 카운터는 게임 초기화로 일일 상한을 우회하지 않도록 유지한다. 현재 일반 명령 영수증과 동일한 보존 정책을 사용하며 heartbeat는 최대 15초에 한 번 보낸다.

관동 관장전은 기존 게임 명령과 계정 잠금·receipt를 재사용한다. `gymProgress`는 서버가 검증한 순차 승리이며 이전 표시용 배지 목록과 분리한다. 관장전 상대 큐와 교대 상태는 `battle.gym`, 최초 포획 이력과 전설 보장 카운터는 게임 JSON에 저장한다. 별도 체육관 DB 테이블은 추가하지 않는다. [현재 계약·정책](../domain/battle/kanto-gyms-and-encounters.md).

### 공통 야생 조우 진행

`EncounterActivityService`가 CLI의 신규 credit와 Desktop의 서버 인정 초를 같은 `EncounterProgressPolicy`에 전달한다. typed 세이브의 `encounterXP`, `encounterProgressRemainder`, `encounterProgressVersion`에 정수/분수/카탈로그 버전을 보존한다. `DesktopActivityDecision.acceptedSeconds`는 성장 XP의 일일 상한과 독립적이다. 유효 epoch 및 활동 확인, 계정 잠금, 기존 receipt 트랜잭션 안에서 하나의 조우만 생성한다. 이전 Desktop 활동 수집 클라이언트는 epoch 전환 시 관측 기준점을 지워 이전 활동을 다음 조우에 소급하지 않는다.
