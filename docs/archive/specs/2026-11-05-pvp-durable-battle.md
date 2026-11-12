> Change history — moved 2026-11-12. Original approval, verification scope and limitations below are preserved. Archival does not invalidate still-applicable requirements. Current-contract route: [docs/domain/battle/pvp.md](../../domain/battle/pvp.md), [docs/architecture/server-and-sync.md](../../architecture/server-and-sync.md). Read this record on demand if a current contract lacks a relevant requirement or evidence.

# Feature Spec: 재접속 가능한 실전 PvP와 장애 보상

> **부분 대체 — 2026-11-09:** 새 온라인 참가를 서버 출생/서버 권한 개체로 제한한다는 전제는 [새 책임 명세](../../specs/2026-11-09-client-server-responsibilities.md)를 따른다. 아래 구현/검증은 보존된 기존 경로의 이력이다. 인증·멱등성·PvP 서버 판정과 복구 등 모순되지 않는 원칙은 유지한다. [새 서버 설계 초안](../../specs/2026-11-09-online-services-design.md)은 로컬 포켓몬 참가·교환·동기화 A/B를 제안하며 아직 계약/코드에 반영되지 않았다. A의 저장본 선택과 B의 동시 진행 합산 모두 미결정이다.

> Status: Verified
> Owner: Product owner
> Last verified against code: 2026-11-05 (미커밋 작업본)
> Related plan: [구현 체크리스트](../plans/2026-11-05-pvp-durable-battle.md)

## Intent

사용자 간 도전 수락을 실제 서버 판정 전투로 연결한다. 앱 종료·네트워크 단절과
전투 수명을 분리하고, 결과 저장 장애로 아이템만 잃는 일을 방지한다.

## Evidence and decisions

| 내용 | 구분 | 근거 |
| --- | --- | --- |
| 현재 초대 수락은 실제 PvP를 생성하지 않는다. | Current fact | `BattleInvitationService.respond` |
| 기존 Battle은 단일 소유자와 NPC의 전투이다. | Current fact | `battle/domain/Battle.kt` |
| HGSS 전투 엔진을 서버에서 재사용한다. | Decision | 사용자 구현 요청 및 서버 판정 방침 |
| 실전 아이템 소비와 HP·PP 저장을 적용한다. | Decision | 사용자 선택: 실전 |
| 시작 시 난수를 정하고 저장 실패 사유 기록 및 아이템 복구를 제공한다. | Decision | 사용자 요청 |
| Pokerogue 코드는 알고리즘 참고 자료로 사용한다. | Decision | 사용자 요청 |

참고: [Pokerogue battle.ts](https://github.com/pagefaultgames/pokerogue/blob/main/src/battle.ts)의
`randSeedInt`는 배틀 시드와 난수 상태를 분리하여 관리한다. 이 원리를 참고하되
우리 서버의 기존 HGSS 계산과 버전 고정 정책을 유지한다. 코드를 복사하지 않는다.

## Scope

- 초대 수락과 전투 생성, 두 참가자의 명령, 종료·기권·재접속·실패 복구.
- 서버가 소유권, 알려진 기술, PP, 아이템 잔량과 효과를 검증한다.
- 기존 지원 기술·아이템 범위를 유지한다. 미지원 효과를 임의의 데미지로 대체하지 않는다.
- 승리 보상·드롭 아이템·랭킹은 별도 정책이 없어 새로 지급하지 않는다.
- 원본 CLI 로그나 프롬프트는 수집하지 않는다.

## Behavior and acceptance criteria

### 확정된 요구사항

- 전투 시작 시 서버의 보안 난수로 시드를 한 번 만들고 영속화한다. 전투와 규칙 버전,
  턴·난수 사용 순서가 같으면 재시도 결과도 같다. 클라이언트가 시드를 지정하지 못한다.
  시드는 기존 AES-GCM 키로 암호화하여 저장하고 종료 후에만 공개한다.
- 서버는 두 사용자의 선택을 받아 우선도·스피드·동률 난수 및 HGSS 엔진으로 판정한다.
  상대의 미확정 선택과 미래 난수 상태는 응답에 노출하지 않는다.
- 턴 상태, 양측 HP·PP·상태이상, 실행된 아이템 소비와 명령 영수증은 한 트랜잭션으로
  저장한다. 실패한 트랜잭션은 소비 자체를 롤백한다.
- 같은 명령 ID의 동일 요청은 원래 결과를 반환하고, 다른 내용의 재사용은 거절한다.
- 커밋 후 응답만 유실된 경우 기존 영수증을 조회한다. 이미 완료한 전투를 환불하지 않는다.
- 연결 단절만으로 즉시 패배시키지 않는다. 같은 계정의 재로그인·다른 기기에서도
  DB의 활성 전투와 이벤트 커서로 복구한다. 서버 재시작으로 시드가 바뀌지 않는다.
- 예외 로그에는 배틀 ID, 명령 ID, 단계, 오류 코드와 서버 stack trace를 남긴다.
  시드·인증정보·원본 게임 저장 JSON은 로그에서 제외한다.
- DB가 사용 가능하면 실패 감사 정보를 실패한 트랜잭션과 분리하여 기록한다.
  DB 자체가 불능이면 구조화 서버 로그를 남기며 DB 저장 성공을 가장하지 않는다.
- 복구는 영속 기록 기반으로 재시도되며, 보상 처리의 중복 실행·동시 실행으로
  아이템이 두 번 지급되지 않는다. 단순 조회·폴링 오류는 보상을 발생시키지 않는다.

### 승인된 장애·운영 정책

- 일시 저장 실패는 동일 명령·동일 난수로 복구한다. 복구할 수 없는 판정 오류는
  전투를 `VOID`로 종결한다. 저장 가능 여부가 불확실하면 `RECOVERY_PENDING`으로
  유지하고, 확인 전에는 새 전투와 해당 자원의 변경을 잠근다.
- `VOID`에서는 해당 전투의 **커밋된 소비 원장에 기록된 아이템 수량만** 반환하고
  양측 HP·PP·상태이상을 시작 전으로 복구한다. 저장 전체를 덮어쓰지 않는다.
  전투 중 획득이 추후 도입되면 동일 원장으로 지급도 취소한다.
- 네트워크 단절은 기존 설계의 턴당 60초 서버 마감 시각을 유지한다. 한쪽만 선택했다면
  미선택 측 시간 초과 패배, 양측 미선택이면 무승부로 정상 종료한다. 시간 초과와
  기권은 장애 무효가 아니므로 아이템을 반환하지 않는다.
- 500턴까지 승패가 나지 않으면 무승부로 종결해 전투·명령 보관 크기를 제한한다.
- 첫 버전은 초대 수락 시 양측 대표 포켓몬을 고정한 1:1이다. 전투 중 교체·진화·기술 변경,
  같은 자원의 다른 게임 명령을 거절한다. 성장 입력은 유실하지 않고 기존 동기화 경로에
  보존한다. 전체 파티 교체전이 필요하면 구현 전에 범위를 변경한다.

## Verification

- 초대 수락 재시도와 동시 수락이 하나의 전투만 생성하는지 검증한다.
- 제3자 접근, 이전 턴, PP 부족, 아이템 부족, 명령 ID 충돌을 검증한다.
- 같은 시드·명령 재실행, 재시작 후 조회·재접속, 상대 선택 비노출을 검증한다.
- 커밋 전 장애와 커밋 후 응답 유실을 각각 주입하여 소비·결과·영수증 정합성을 검증한다.
- 여러 턴 소비 후 무효화, 보상 중 장애·중복 실행, DB 불능 후 복구를 검증한다.
- API 계약, 모듈 경계, API lint/test 및 macOS 테스트를 수행한다.
- 실제 두 계정 UI 검증을 자동 테스트와 구분하여 보고한다.

## Documentation and wiki impact

구현 시 `docs/domain/battle/`, `docs/architecture/server-and-sync.md`, OpenAPI,
운영 복구 절차 및 Obsidian의 사용자 간 배틀 흐름 문서를 함께 갱신한다.
현재 문서는 의도이며 실제 PvP 구현 완료를 의미하지 않는다.

## Change record

- 2026-11-05: 실전·난수·장애 보상 요구사항과 운영 정책 초안 작성. 사용자 “구현진행”으로 승인, 구현 시작.
- 2026-11-05: 서버·macOS 구현 및 아래 범위 검증 완료. 실제 두 Mac 온라인 조작과 운영 DB 장애 전환은 미실행.

### 검증 결과

- `make api-lint api-test contract-lint`: 성공. API 37개 클래스/149개 테스트, 실패·스킵 없음.
- `PvpBattleIntegrationTest` 10개: 초대 수락 재시도, 권한, HTTP 인증·명령, 동시 선택,
  명령 충돌·재시도, 시드 암호화·재현, 판정/커밋 실패, 실패 감사, 보상 실패 후 재처리,
  시간 초과, 계정 삭제를 격리 PostgreSQL에서 확인했다.
- 재시작 복구는 DB에 남은 선택·실패 표시를 다시 읽고 재처리하는 테스트 및 스냅샷
  직렬화/복원으로 검증했다. 실제 API 프로세스를 종료하고 재기동한 시험은 수행하지 않았다.
- `make macos-test`: PetDomain 53, TokenUsageTracking 11, PetPresentation 52,
  AppUpdates 8개 성공. 마지막 GameNotifications 실행은 종료 코드 137로 중단됐다.
  같은 GameNotifications 스킴을 독립 재실행해 5개 성공. 총 129개 성공 결과를 확인했다.
- 최신 `xcodebuild ... -scheme PokeAIlday ... build`: 성공.
- PvP 활성/무효/종료 화면을 512×768 오프스크린으로 렌더링하고 활성·무효 이미지를 확인했다.
  산출물은 `docs/generated/hgss-audit/pvp-{active,void,finished}.png`이며 테스트에서 재생성한다.
- `git diff --check` 및 새 설계·계획·정책·운영 문서의 내부 링크 검사: 성공.
- 미검증: 실제 두 계정 앱 동시 조작, Mac 절전/네트워크 단절, 실제 PostgreSQL 연결 단절,
  운영 로그 수집·장기 장애 복구, 목표 CCU 부하 시험. 자동 장애 주입 테스트가 이를 모두 증명하지 않는다.
