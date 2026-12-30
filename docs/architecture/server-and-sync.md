# 서버·온라인 서비스·세이브 동기화

## 승인된 목표 경계 (2026-11-09)

싱글플레이 성장·조우·전투·포획·관장전은 macOS에서 판정한다. 서버는 계정/기기 세션·로그아웃·회원탈퇴, PvP 판정, 교환 소유권, 클라우드 세이브·동기화를 맡는다. 로컬 포켓몬을 캐주얼 PvP·교환에 그대로 사용하되 오프라인 성장의 진위를 인증한다고 주장하지 않는다.

[책임 명세](../specs/2026-11-09-client-server-responsibilities.md)와 [ADR-0002](../adr/0002-local-game-and-online-services.md)가 과거 서버 소유 싱글플레이 목표를 부분 대체한다. [서버 구현 초안](../specs/2026-11-09-online-services-design.md)에는 A(충돌 저장본 선택)와 B(동시 진행 합산)가 모두 미결정으로 기록되어 있다.

**현재 구현과 구분:** 앱은 여전히 로컬 전용이고 서버의 기존 성장·활동·NPC전·세이브/PvP 코드는 보존되어 있다. 새 계약/교환/로컬 참가 어댑터는 구현되지 않았다. 아래의 기존 동기화/서버 권위 설명은 보존된 온라인 구현과 이행 전 동작이며, 새 클라이언트가 따라야 할 목표 정책으로 해석하지 않는다.

## v0.1.0 실행 경계 (2026-11-06)

현재 macOS 기본 빌드는 서버 없는 로컬 싱글플레이 전용이다. 아래의 OAuth·동기화·서버 명령
설계와 구현은 후속 온라인 모드용으로 보존한다. 로컬 저장을 온라인 저장으로 자동 복사하거나
업로드하지 않는다. 로컬 기록은 향후 온라인 경기의 신뢰 근거가 아니다.
자세한 경계는 [macOS 런타임](macos-runtime.md)과 [로컬 명세](../archive/specs/2026-11-06-local-single-player-v010.md)를 따른다.

## 보존된 서버 구현의 책임 (이행 전)

Spring Boot 서버는 GitHub·Google 인증, 기기 세션, 활동 크레딧 중복 제거, 게임 상태 동기화와 전투 결과를 담당한다. 다기기 활성화 이후 성장·조우는 서버가 계산한다. 다만 로컬 CLI 활동은 클라이언트가 보고하는 것으로 서버가 실제 토큰 사용의 진위를 증명하지는 않는다.

## 영속성 및 삭제

JPA aggregate는 공통 `BaseEntity`에서 생성·수정 시각과 `deleted_at` timestamp soft delete를 상속한다. ID와 `@Version`은 엔터티별로 선언한다. 엔터티 간 관계는 객체 참조 대신 ID 컬럼으로 저장하고, 조회는 `DSLContext`로 필요한 열만 join/projection한다. 데이터베이스 FK와 cascade는 사용하지 않으므로 use case가 참조의 존재·소유권을 검증하고 삭제 시 관련 데이터 생명주기를 명시적으로 처리한다. jOOQ 조회는 soft-deleted aggregate를 직접 제외한다.

JPA Open Session in View는 비활성화한다. HTTP 응답은 DTO로 구성하며, 트랜잭션이 끝난 Hibernate 연결을 요청 종료까지 보유한 채 후속 jOOQ 조회용 연결을 기다리지 않게 한다. 관련 회귀와 부하 근거는 [PvP 용량 검증](../archive/specs/2026-11-06-pvp-load-capacity.md)을 따른다.

## 동기화 원칙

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

1. 서버는 GitHub OAuth와 Google OpenID Connect로 기기별 세션을 발급한다. 제공자 토큰을 저장하지 않는다. 현재 macOS 온라인 코드에는 GitHub 경로만 있고 로컬 전용 빌드에서 로그인은 비활성이다.
2. macOS 앱은 게임 데이터를 로컬에 먼저 저장한 뒤, 저장 문서 전체를 `expectedVersion`과 함께 전송한다.
3. 서버는 인증 세션의 사용자 ID를 기준으로 버전을 검사하고 DB 트랜잭션에서 저장한다.
4. 버전이 다르면 `409 STALE_STATE_VERSION`과 서버 스냅샷을 반환한다. 클라이언트는 로컬/서버본을 보존해 사용자가 선택하게 한다.
5. 재시도 중에도 로컬 데이터는 지우지 않는다. AI 원본 로그와 토큰별 카운터는 서버로 전송하지 않는다.
6. 서버본과 로컬본이 모두 있으면 최초 로그인에서도 사용자 선택을 받는다. 변경되지 않은 세이브는
   지문으로 판별해 업로드하지 않으며, 실패한 변경은 앱 활성 중 30초 간격으로 재시도한다.
7. 세션은 30일 만료이며 만료 7일 전부터 API 요청 시 회전한다. 이미 만료된 세션은 기존 제공자로 로그인을 다시 한다.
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

### 실전 PvP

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

- `app_users`: 주 로그인 제공자, 표시 이름, 제품 사용자 ID. `login_identities`는 제공자별 식별자를 제품 사용자 ID에 매핑한다.
- `device_sessions`: 해시된 기기 세션 토큰, 기기 식별자, 폐기/만료 시각.
- `game_saves`: 계정별 JSON 스냅샷, 스키마 버전, optimistic lock 버전.
- `oauth_states`, `login_codes`: 짧은 만료 시간을 갖는 일회성 OAuth state와 앱 교환 코드.
- `usage_events`: 멱등 키, 정규화된 사용량, XP 결과, 발생 시각.
- `daily_xp_totals`: 30일 뒤 압축한 일별 집계.
- `game_states`: 사용자별 현재 게임 스냅샷과 `state_version`.

## 오류 계약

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

로그아웃은 현재 기기 세션을 폐기하고 로컬 펫은 유지한다. 회원탈퇴는
`DELETE /v1/auth/account`로 서버 계정·세션·로그인 코드·세이브·명령 영수증·전투 기록을
하나의 트랜잭션에서 삭제한다. identity의 동기 `AccountDeleting` 이벤트를 각 모듈이 처리한다.
토큰 갱신·기기 폐기·회원탈퇴는 세션 행보다 계정 행을 먼저 잠근다. 기기 폐기가 갱신을 기다린 경우 새로 발급된 세션도 폐기한다. 탈퇴가 먼저 커밋되면 갱신은 401을 반환하고, 갱신이 먼저 커밋되면 탈퇴가 후속 세션까지 삭제한다.
탈퇴 성공 후 요청한 Mac의 로컬 게임도 초기화한다. 다른 기기의 로컬 파일과 원본 CLI 로그,
GitHub·Google 계정 자체는 이 기능의 삭제 대상이 아니다. 실패 시 로컬 초기화하지 않는다.
백업 보관본의 즉시 삭제는 보장하지 않는다. [정책](../specs/2026-11-05-account-lifecycle.md)

초기 세이브 PUT과 지연 실시간 버전 이벤트도 같은 계정 행을 먼저 잠근다.
탈퇴가 먼저 커밋된 계정의 PUT은 401로 종료되고, 지연 이벤트는 버전 프로젝션을 만들지 않고 완료된다.

### GitHub 및 Google 로그인 설정

API 환경에 `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET`, `GITHUB_CALLBACK_URL`을 설정한다.
Callback URL은 API의 `/v1/auth/github/callback`이어야 한다. 앱에는 client secret을 포함하지 않는다.
macOS 로그인은 `ASWebAuthenticationSession`을 사용하고 `pokeailday://auth/callback`으로 복귀한다.
릴리스 빌드의 `PokeAIldayAPIBaseURL`에는 실제 API 주소를 설정한다. 개발 중에는 `POKEAILDAY_API_URL` 환경 변수로 덮어쓸 수 있다.
Google 웹 애플리케이션 클라이언트는 `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `GOOGLE_CALLBACK_URL`을 사용한다. HTTPS 콜백은 `/v1/auth/google/callback`에 등록한다. 설정이 없는 제공자만 503을 반환한다.
두 제공자는 `/v1/auth/{provider}/start`에서 시작한다. Google은 openid 범위만 요청하고 공개키로 서명을 확인한 ID 토큰의 발급자·대상·만료·발급 시각·nonce를 검사한다. GitHub는 사용자 API의 숫자 ID와 로그인 이름을 사용한다.
V21은 기존 사용자 UUID를 유지하면서 식별자를 (provider, provider_subject)로 전환한다. Google sub는 문자열 그대로 저장하고 임의의 게임 표시 이름을 부여한다. 미연결 제공자로 일반 로그인하면 별도 계정과 세이브가 생성된다. 연결하려면 아래 절차를 먼저 사용한다. 열 이름이 바뀌므로 구 서버와 새 서버를 같은 스키마에서 동시에 실행하지 않는다.
OAuth 시작 상태는 10분 만료이며 같은 제공자의 콜백에서 한 번만 사용된다. 취소와 상류 인증 실패도 상태를 소비한다.
시작 요청과 60초 주기 정리에서 만료 상태를 삭제한다. API 인스턴스는 DB에서
승인을 직렬화하며, 동시에 유효한 상태가 10,000개면 신규 시작에 HTTP 429를 반환한다.
만료된 콜백은 제공자에 요청하지 않고 `invalid_state`로 돌아간다.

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

## 첫 실행과 저장 복원 확인

macOS의 첫 포켓몬 진입은 새 모험과 기존 모험 불러오기를 분리한다. `GameSyncClient.inspectExistingSave`는 기존 인증 또는 로그인 후 GET으로 저장 존재 여부를 확인하고 서버 저장이 있으면 기존 충돌 선택 절차를 사용한다. 확인 전·확인 실패 상태는 로컬 `pokeailday.restore-review-required`에 보존하며 서버 쓰기와 활동 활성화를 막는다. 성공한 확인 또는 명시적 로그아웃/탈퇴 시 해당 게이트를 해제한다. 미로그인 새 로컬 모험은 가능하지만 다음 로그인에서 서버 확인을 다시 거쳐야 한다.

빈 파티의 로컬 토큰 기준점은 로컬에 저장할 수 있으나 서버로 업로드하지 않는다. 확인 중 생성 차단, 초기화된 빈 저장으로 기존 저장을 덮어쓰는 UI 차단, 기존 서버 권한/충돌 선택 규칙을 함께 적용한다. 연결 상태는 `GameConnectionPhase`로 표시하고 현재 패널의 다시 확인은 저장·연결 확인에 한정한다. 알 수 없는 결과의 게임 명령을 새 ID로 재발행하지 않는다.

획득 안내 대상 개체 UUID는 로컬 `first-pokemon-guide-id`로 보관한다. 완료/나중에 선택 또는 해당 개체가 없는 저장본으로 복원되면 폐기한다. 이는 클라이언트 안내 상태이며 게임 JSON/API에는 추가하지 않는다. [온보딩 스펙](../archive/specs/2026-11-06-first-pokemon-onboarding.md).

## Desktop 동행 활동 (이전 클라이언트 호환)

현재 macOS 앱은 전면 상태를 수집하거나 heartbeat를 보내지 않는다. 아래 서버 계약은 유지한다. [작업 반응 정책](../archive/specs/2026-11-11-confirmed-agent-activity.md).

`POST /v1/game/activity/desktop`은 인증된 기기에서 provider·활동 초·eventId와 선택적 조우 epochId를 받는다. 대화나 입력 내용은 받지 않는다. `desktop_activity`의 계정별 UTC 일일 합계·부분 시간·연속 기기/시각·최근 CLI 시각을 기존 세이브 잠금 안에서 jOOQ로 갱신한다. XP가 발생하면 기존 성장 서비스/JPA 세이브 및 명령 영수증과 같은 트랜잭션에 저장한다. 최초/오프라인/절전 간격을 보상하지 않는다. 이 카운터는 게임 초기화로 일일 상한을 우회하지 않도록 유지한다. 현재 일반 명령 영수증과 동일한 보존 정책을 사용하며 heartbeat는 최대 15초에 한 번 보낸다.

관동 관장전은 기존 게임 명령과 계정 잠금·receipt를 재사용한다. `gymProgress`는 서버가 검증한 순차 승리이며 이전 표시용 배지 목록과 분리한다. 관장전 상대 큐와 교대 상태는 `battle.gym`, 최초 포획 이력과 전설 보장 카운터는 게임 JSON에 저장한다. 별도 체육관 DB 테이블은 추가하지 않는다. [현재 계약·정책](../domain/battle/kanto-gyms-and-encounters.md).

### 공통 야생 조우 진행

`EncounterActivityService`가 CLI의 신규 credit와 Desktop의 서버 인정 초를 같은 `EncounterProgressPolicy`에 전달한다. typed 세이브의 `encounterXP`, `encounterProgressRemainder`, `encounterProgressVersion`에 정수/분수/카탈로그 버전을 보존한다. `DesktopActivityDecision.acceptedSeconds`는 성장 XP의 일일 상한과 독립적이다. 유효 epoch 및 활동 확인, 계정 잠금, 기존 receipt 트랜잭션 안에서 하나의 조우만 생성한다. 이전 Desktop 활동 수집 클라이언트는 epoch 전환 시 관측 기준점을 지워 이전 활동을 다음 조우에 소급하지 않는다.

## 서버의 추가 로그인 수단 연결

[연결 명세](../specs/2026-12-30-linked-login-providers.md)와 [OpenAPI](../../packages/api-contracts/openapi.yaml)를 따른다. 현재 앱의 로컬 전용 정책은 유지한다.

- 로그인한 사용자는 `GET /v1/auth/providers`에서 자신의 제공자 이름만 확인한다. 외부 계정 ID는 공개하지 않는다.
- `POST /v1/auth/{provider}/link/start`는 로그인 코드 교환 후 10분 이내의 세션을 요구한다. 갱신된 세션과 V22 이전 세션은 기존 제공자로 다시 로그인해야 한다. 앱은 응답의 authorizationUrl만 브라우저에서 열고 Bearer 토큰을 전달하지 않는다.
- 기존 콜백은 로그인에는 code, 연결에는 linkCode를 돌려준다. linkCode로는 로그인할 수 없다. 앱은 자신이 시작한 연결에서만 사용자 확인 후 같은 세션으로 `POST /v1/auth/{provider}/link/confirm`에 linkCode를 보낸다. 2분 이내 한 번만 사용할 수 있다.
- 계정별로 GitHub 하나와 Google 하나까지 연결한다. 각 외부 계정은 게임 계정 하나에만 속한다. 충돌하면 409로 거절하고 양쪽 저장을 보존한다. 주 제공자만 로그인할 때 표시 이름을 갱신할 수 있다. 최초 가입 시 가입 제공자가 주 제공자다. 기존 계정 간 병합은 지원하지 않는다.
- V22는 기존 식별자를 login_identities로 이전한다. 기존 게임 계정 UUID와 세이브는 유지된다. 이전 서버의 쓰기를 중지하고 마이그레이션해야 한다. 탈퇴 트랜잭션에서 연결과 미완료 인증을 함께 삭제한다.

## 개별 로그인 수단 해제

[해제 명세](../specs/2026-12-30-unlink-login-provider.md)에 따라 `DELETE /v1/auth/providers/{provider}`는 인증된 본인 계정의 GitHub 또는 Google 연결 하나를 해제한다. 앱과 외부 제공자의 계정, 게임 세이브는 삭제하지 않는다.

- 최근 10분 내 로그인 코드를 교환한 기기 세션이 필요하다. 계정 잠금 안에서 다시 조회해 마지막 하나라면 409, 남은 수단의 서버 설정이 누락됐다면 503을 반환한다. 설정 검사 중 외부 제공자에 접속하지 않는다.
- 성공하면 204를 반환한다. 남은 제공자가 주 제공자가 된다. 해제된 수단과 출처 미상의 세션 및 미사용 로그인 코드는 폐기되므로 요청한 세션도 종료될 수 있다. 유지된 세션은 계속 사용할 수 있다.
- V23에서 로그인 코드와 기기 세션에 인증 출처를 기록한다. 세션 갱신은 출처를 계승하되 최근 인증 시각을 갱신하지 않는다. 해제 시 연결 버전을 올려 이미 외부 인증 중인 연결 콜백도 거절한다.
- 해제한 수단을 같은 게임 계정에서 다시 쓰려면 남은 수단으로 로그인해 추가 연결부터 진행한다. 해제한 수단으로 일반 로그인부터 하면 별도 계정이 생성된다.
