# Feature Spec: GitHub 계정 및 게임 세이브 동기화

> **부분 대체 — 2026-11-09:** 상시 오프라인을 비목표로 두고 싱글플레이를 서버 명령으로 이관한다는 후속 목표는 [새 책임 명세](2026-11-09-client-server-responsibilities.md)를 따른다. 아래 구현/검증은 보존된 기존 경로의 이력이다. 인증·멱등성·PvP 서버 판정과 복구 등 모순되지 않는 원칙은 유지한다. [새 서버 설계 초안](2026-11-09-online-services-design.md)은 로컬 포켓몬 참가·교환·동기화 A/B를 제안하며 아직 계약/코드에 반영되지 않았다. A의 저장본 선택과 B의 동시 진행 합산 모두 미결정이다.

> Status: Implemented; compile and contract checks passed
> Owner: PokeAIlday
> Last verified against code: 2026-11-03
> Related plan: `../plans/2026-11-03-github-account-game-save-sync-implementation.md`

## Intent

사용자는 다른 PC에서도 같은 펫, 배지, 소지금, 보관함을 이어서 플레이한다. GitHub OAuth로
계정을 연결하고 서버의 PostgreSQL을 세이브 기준 저장소로 사용한다. AI CLI의 원본 로그,
토큰 세부 카운터, 사용자 프롬프트는 계속 기기에만 남긴다.

## Decisions

- 첫 GitHub 로그인 시 기존 로컬 세이브가 있고 서버 세이브가 없으면 서버에 한 번 가져온다.
- GitHub OAuth는 API 서버에서 authorization code 교환을 수행하며 GitHub access token은
  서버에 보관하지 않는다. 기기별 opaque bearer session은 해시만 저장하고 30일 만료 및
  명시적 회전을 지원한다. OAuth secret은 앱에 넣지 않는다.
- 기기별 세션을 나열하고 기기 단위로 폐기할 수 있다. macOS Keychain에 세션 토큰을 보관한다.
- 게임 세이브 전체를 버전이 있는 JSON 문서로 동기화한다. 성공 응답 때 서버가 version을
  증가시키며 `expectedVersion`이 현재값과 다르면 `409`로 양쪽 버전을 돌려준다.
- 로그인 시 서버본과 로컬본이 모두 있으면 어느 한쪽을 자동 덮어쓰지 않고 사용자가 선택한다.
  동시 수정도 자동 병합하거나 최신 시각 기준 덮어쓰지 않는다. 선택 전에 양쪽 스냅샷을 보존한다.
- 일시 네트워크 실패 시 로컬 저장을 유지하고 30초 주기로 재시도한다. 변경 지문으로 중복
  업로드를 생략하고, 상시 오프라인 게임 모드는 목표가 아니며 실패 상태와 재시도는 UI에 드러낸다.
- 서버는 게임 세이브 JSON과 사용자/기기/세션 메타데이터만 저장한다. 원본 AI 사용 로그와
  provider별 토큰 카운터는 받지 않는다.
- 초기 다기기 전환은 `gamesync` 모듈의 버전 관리 JSON 스냅샷으로 제공한다. 이는 전투 결과의
  서버 권위 판정이 아니며, NPC/PvP 서버 명령을 도입할 때 진행·컬렉션·배틀 bounded context가
  각각 상태를 소유하도록 옮기는 이행 경계다.

## Scope

- GitHub OAuth 시작/callback, device session 발급/갱신/폐기, 사용자 및 기기 목록.
- 인증된 게임 세이브 GET/PUT, 최초 가져오기, optimistic concurrency, 충돌 복구 선택.
- macOS 로그인 진입, Keychain 세션 보관, 시작 시 pull, 로컬 변경 push, 재시도와 충돌 상태.
- 기존 `TrainerGame` 저장값과 포획 대기 포켓몬을 새 동기화 모델에 보존하며 로컬 데이터는 서버 성공 전 삭제하지 않는다.

## Acceptance criteria

1. GitHub 로그인을 마친 사용자의 로컬 세이브가 빈 서버 계정에 한 번만 초기화된다.
2. 두 번째 기기 로그인은 서버 세이브를 불러와 사용자 데이터와 보관함을 재현한다.
3. 서버 version이 예상과 다르면 서버 데이터는 덮어쓰지 않고 충돌 정보를 반환한다.
4. 네트워크 오류 후 로컬 세이브는 유지되고 재전송 가능하며, 성공 시 서버 version이 갱신된다.
5. 특정 기기 세션 폐기는 그 기기의 모든 세션을 거부하고 다른 기기는 유지한다.
6. GitHub access token, AI 원본 로그, 토큰 카운터는 DB/API payload에 저장하지 않는다.

## Out of scope

- 사용량/XP 동기화, PVP, 이벤트 소싱, 필드 단위 자동 병합, 계정 간 데이터 이전.
- 외부 웹 로그인 UI, GitHub 조직 제한, 유료 구독.

## Verification

- API: OAuth state, session rotation/revocation, save create/update/conflict, payload limits.
- Database: Flyway migration and ownership constraints.
- macOS: Keychain and API client build; do not launch the app unless separately requested.
- OpenAPI lint and API/app compile. Automated tests are not included in this implementation pass.
